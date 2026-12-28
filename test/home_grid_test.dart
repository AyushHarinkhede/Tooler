import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/calculator_screen.dart';
import 'package:tooler/screens/currency_screen.dart';
import 'package:tooler/screens/home_screen.dart';
import 'package:tooler/screens/weather_screen.dart';
import 'package:tooler/services/app_update_service.dart';
import 'package:tooler/services/currency_rate_service.dart';
import 'package:tooler/services/pedometer_sensor_service.dart';
import 'package:tooler/services/sos_service.dart';
import 'package:tooler/services/storage_service.dart';
import 'package:tooler/services/weather_telemetry_service.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/utils/calculator_math.dart';
import 'package:tooler/widgets_3d/customize_home_sheet.dart';
import 'package:tooler/widgets_3d/tooler_clock_widget_preview.dart';
import 'package:tooler/widgets_3d/tooler_hover_sheet.dart';
import 'package:tooler/widgets_3d/tooler_svg_icons.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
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
      const MethodChannel('com.tooler.tooler/app_updater'),
      (call) async {
        if (call.method == 'getCurrentVersionInfo') {
          return {
            'versionName': '1.0.69',
            'versionCode': 43008,
            'canInstallPackages': true,
          };
        }
        return null;
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/app_updater_events'),
      (_) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/sos'),
      (call) async {
        if (call.method == 'resolveCountryAndLocation') {
          return {'countryCode': 'IN', 'countryName': 'India'};
        }
        return null;
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/network_speed'),
      (call) async {
        if (call.method == 'isDeviceOnline') return true;
        return null;
      },
    );
  });

  tearDown(() {
    SosService().resetCacheForTest();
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
      const MethodChannel('com.tooler.tooler/app_updater'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/app_updater_events'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/sos'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/network_speed'),
      null,
    );
  });

  testWidgets(
      'HomeScreen removes category chips & favorite tags, renders ALL sections side-by-side in 2 columns, and allows animated drag-and-drop reordering of every card including Calculator',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 920));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    // 1. Legacy category chips, Tool Pack filter chips, Recently Used strip & Favorite tags are gone
    expect(find.byKey(const ValueKey('home_tool_pack_chips')), findsNothing);
    expect(find.byKey(const ValueKey('tool_pack_chip_All')), findsNothing);
    expect(find.byKey(const ValueKey('tool_pack_chip_Hardware')), findsNothing);
    expect(find.byKey(const ValueKey('tool_pack_chip_Text & Media')), findsNothing);
    expect(find.byKey(const ValueKey('tool_pack_chip_Security')), findsNothing);
    expect(find.byKey(const ValueKey('tool_pack_chip_Math/Network')), findsNothing);
    expect(find.byKey(const ValueKey('home_pinned_recent_strip')), findsNothing);
    expect(find.byKey(const ValueKey('home_customize_layout_btn')), findsNothing);
    expect(find.text('Recently Used'), findsNothing);
    expect(find.text('Customize'), findsNothing);
    expect(find.text('All'), findsNothing);
    expect(find.text('Hardware'), findsNothing);
    expect(find.text('Text & Media'), findsNothing);
    expect(find.text('Math/Network'), findsNothing);
    expect(find.text('Calculate'), findsNothing);
    expect(find.text('Convert'), findsNothing);
    expect(find.text('Time & Tasks'), findsNothing);
    expect(find.byIcon(Icons.favorite_rounded), findsNothing);
    expect(find.byIcon(Icons.favorite_outline_rounded), findsNothing);

    final searchField = tester.widget<TextField>(find.byType(TextField));
    expect(searchField.decoration?.hintText, 'Search tools');

    // 2. Both top tools (Calculator, Calendar, Weather, Games) AND lower tools (Step Counter, Clock)
    // render side-by-side in the same 2-column grid
    final calcFinder = find.text('Calculator');
    final calFinder = find.text('Calendar');
    final weatherFinder = find.text('Weather');
    final gamesFinder = find.text('Games');
    final stepsFinder = find.text('Step Counter');
    final clockFinder = find.text('Clock');

    expect(calcFinder, findsOneWidget);
    expect(calFinder, findsOneWidget);
    expect(weatherFinder, findsOneWidget);
    expect(gamesFinder, findsOneWidget);
    expect(stepsFinder, findsOneWidget);
    expect(clockFinder, findsOneWidget);
    expect(find.text('Number'), findsOneWidget);
    expect(find.text('NFC Reader'), findsOneWidget);
    expect(find.text('IR Remote'), findsOneWidget);
    expect(find.text('Device Test'), findsOneWidget);
    expect(find.text('SOS'), findsOneWidget);
    expect(find.text('Table'), findsOneWidget);
    expect(find.text('QR Scan'), findsOneWidget);
    expect(find.text('Clone'), findsOneWidget);
    expect(find.text('Noise Capture'), findsOneWidget);
    expect(find.text('NoiseCapture'), findsNothing);

    final calcBox = tester.getRect(find.byKey(const ValueKey('tool_card_calc')));
    final calBox = tester.getRect(find.byKey(const ValueKey('tool_card_calendar')));
    final weatherBox = tester.getRect(find.byKey(const ValueKey('tool_card_weather')));
    final stepsBox = tester.getRect(find.byKey(const ValueKey('tool_card_steps')));
    final clockBox = tester.getRect(find.byKey(const ValueKey('tool_card_alarm')));

    // Calculator & Calendar share row 0; Step Counter & Clock share row 2 side-by-side
    expect((calcBox.top - calBox.top).abs(), lessThan(1.0));
    expect(calBox.left, greaterThan(calcBox.left));
    expect((stepsBox.top - clockBox.top).abs(), lessThan(1.0));
    expect(clockBox.left, greaterThan(stepsBox.left));
    expect(stepsBox.top, greaterThan(weatherBox.top));

    // 3. Long-press & drag Calculator onto Calendar's right slot (swapping row 0 left/right)
    final calcCard = find.byKey(const ValueKey('tool_card_calc'));
    final calCard = find.byKey(const ValueKey('tool_card_calendar'));
    final calcCenter = tester.getCenter(calcCard);
    final calCenter = tester.getCenter(calCard);

    final gesture = await tester.startGesture(calcCenter);
    await tester.pump(const Duration(milliseconds: 350)); // Trigger LongPressDraggable
    await gesture.moveTo(calCenter);
    await tester.pump(const Duration(milliseconds: 120));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 320));

    // Order is updated and persisted in StorageService
    final savedOrder = await StorageService().loadToolOrder();
    expect(savedOrder.first, 'calendar');
    expect(savedOrder[1], 'calc');

    // Visual layout reflects the swap: Calendar is now on the left of Calculator
    expect(
      tester.getTopLeft(find.text('Calendar')).dx,
      lessThan(tester.getTopLeft(find.text('Calculator')).dx),
    );

    // Also verify a lower tool (Step Counter) can be dragged up into top row!
    final stepsCard = find.byKey(const ValueKey('tool_card_steps'));
    final calSwappedCenter = tester.getCenter(find.byKey(const ValueKey('tool_card_calendar')));
    final stepsCenter = tester.getCenter(stepsCard);

    final gesture2 = await tester.startGesture(stepsCenter);
    await tester.pump(const Duration(milliseconds: 350));
    await gesture2.moveTo(calSwappedCenter);
    await tester.pump(const Duration(milliseconds: 120));
    await gesture2.up();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 320));

    final updatedOrder = await StorageService().loadToolOrder();
    expect(updatedOrder.first, 'steps');

    // Verify order persists across a fresh HomeScreen mount
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    final reloadedStepsBox =
        tester.getRect(find.byKey(const ValueKey('tool_card_steps')));
    final reloadedCalBox =
        tester.getRect(find.byKey(const ValueKey('tool_card_calendar')));
    expect((reloadedStepsBox.top - reloadedCalBox.top).abs(), lessThan(1.0));
    expect(reloadedStepsBox.left, lessThan(reloadedCalBox.left));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets(
      'HomeScreen uses a blurred translucent faded header above full edge-to-edge scrollable content',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    final headerFinder = find.byKey(const ValueKey<String>('home_blurred_header'));
    expect(headerFinder, findsOneWidget);
    expect(
      find.descendant(of: headerFinder, matching: find.byType(BackdropFilter)),
      findsWidgets,
    );

    final scrollFinder = find.byType(CustomScrollView).first;
    final scrollRect = tester.getRect(scrollFinder);
    final headerRect = tester.getRect(headerFinder);
    // Scroll container starts edge-to-edge at y=0 directly behind the blurred header
    expect(scrollRect.top, closeTo(0.0, 1.0));
    expect(headerRect.top, closeTo(0.0, 1.0));

    final double initialCalcTop =
        tester.getRect(find.byKey(const ValueKey('tool_card_calc'))).top;
    expect(initialCalcTop, greaterThan(headerRect.bottom));

    // Multi-band progressive blur uses one shared BackdropGroup + 6 disjoint BackdropFilter strips
    expect(
      find.descendant(
        of: headerFinder,
        matching: find.byType(BackdropGroup),
      ),
      findsOneWidget,
    );
    final blurCount = tester
        .widgetList<BackdropFilter>(
          find.descendant(
            of: headerFinder,
            matching: find.byType(BackdropFilter),
          ),
        )
        .length;
    expect(blurCount, equals(6));

    // A tiny initial scroll does NOT immediately hide the header (threshold guard)
    await tester.drag(scrollFinder, const Offset(0, -45));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getRect(headerFinder).top, closeTo(0.0, 1.0));

    // Sustained upward scroll moves content further -> header smoothly slides up & hides off-screen
    await tester.drag(scrollFinder, const Offset(0, -340));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final double scrolledCalcTop =
        tester.getRect(find.byKey(const ValueKey('tool_card_calc'))).top;
    expect(scrolledCalcTop, lessThan(headerRect.bottom));
    expect(tester.getRect(headerFinder).bottom, lessThanOrEqualTo(0.0));

    // Downward scroll immediately slides the header back down into view
    await tester.drag(scrollFinder, const Offset(0, 60));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 340));
    expect(tester.getRect(headerFinder).top, closeTo(0.0, 1.0));
    expect(tester.getRect(headerFinder).bottom, greaterThan(40.0));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  test('CalculatorMath detects, normalizes, and evaluates search calculations', () {
    final add = CalculatorMath.tryEvaluateSearch('25+75');
    expect(add, isNotNull);
    expect(add!.expression, '25+75');
    expect(add.answer, '100');

    final mul = CalculatorMath.tryEvaluateSearch(' 12 * 8 ');
    expect(mul, isNotNull);
    expect(mul!.expression, '12×8');
    expect(mul.answer, '96');

    final div = CalculatorMath.tryEvaluateSearch('100/4=');
    expect(div, isNotNull);
    expect(div!.expression, '100÷4');
    expect(div.answer, '25');

    final pct = CalculatorMath.tryEvaluateSearch('50%');
    expect(pct, isNotNull);
    expect(pct!.answer, '0.5');

    final root = CalculatorMath.tryEvaluateSearch('sqrt(144)');
    expect(root, isNotNull);
    expect(root!.answer, '12');
    expect(CalculatorMath.requiresScientificMode(root.expression), isTrue);

    final twoPi = CalculatorMath.tryEvaluateSearch('2*pi');
    expect(twoPi, isNotNull);
    expect(twoPi!.expression, '2×π');
    expect(double.parse(twoPi.answer), closeTo(6.28318531, 1e-6));

    // Mid-typing operator is recognized as a math query but avoids bogus answer
    expect(CalculatorMath.isSearchMathCandidate('25+'), isTrue);
    expect(CalculatorMath.tryEvaluateSearch('25+'), isNull);

    // Non-math tool search inputs do not hijack normal tool search
    expect(CalculatorMath.tryEvaluateSearch('5g'), isNull);
    expect(CalculatorMath.tryEvaluateSearch('112'), isNull);
    expect(CalculatorMath.tryEvaluateSearch('calc'), isNull);
    expect(CalculatorMath.tryEvaluateSearch('log'), isNull);
    expect(CalculatorMath.tryEvaluateSearch('-5'), isNull);
  });

  testWidgets(
      'HomeScreen search evaluates calculations in a separate answer card with Calculator icon, suggests Calculator, and shifts directly into CalculatorScreen',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 920));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    final searchFieldFinder = find.byType(TextField);
    expect(searchFieldFinder, findsOneWidget);

    // Plain keyword search does not render calculation answer card
    await tester.enterText(searchFieldFinder, '5g');
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byKey(const ValueKey<String>('home_search_calc_card')), findsNothing);

    // Typing an arithmetic expression shows the separate pre-answer container + Calculator icon + Calculator suggestion tile
    await tester.enterText(searchFieldFinder, '12 * 8');
    await tester.pump(const Duration(milliseconds: 120));

    final calcCardFinder = find.byKey(const ValueKey<String>('home_search_calc_card'));
    final calcIconFinder = find.byKey(const ValueKey<String>('home_search_calc_icon'));
    final suggestedCalcTileFinder = find.byKey(const ValueKey<String>('tool_card_calc'));
    expect(calcCardFinder, findsOneWidget);
    expect(calcIconFinder, findsOneWidget);
    expect(suggestedCalcTileFinder, findsOneWidget);
    expect(find.text('12×8'), findsOneWidget);

    final answerTextFinder = find.descendant(
      of: calcCardFinder,
      matching: find.text('= 96'),
    );
    expect(answerTextFinder, findsOneWidget);
    final answerText = tester.widget<Text>(answerTextFinder);
    expect(answerText.style?.color, darkTheme.primary);

    // Tapping the side Calculator icon shifts the search calculation directly into CalculatorScreen
    await tester.tap(calcIconFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.byType(CalculatorScreen), findsOneWidget);
    expect(find.text('12×8'), findsWidgets);
    expect(find.text('= 96'), findsWidgets);

    // Dismiss Calculator sheet and test scientific calculation handoff via Calculator tile
    Navigator.of(tester.element(find.byType(CalculatorScreen))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    await tester.enterText(searchFieldFinder, 'sqrt(144)');
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byKey(const ValueKey<String>('home_search_calc_card')), findsOneWidget);
    expect(find.text('= 12'), findsOneWidget);
    expect(suggestedCalcTileFinder, findsOneWidget);

    await tester.tap(suggestedCalcTileFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.byType(CalculatorScreen), findsOneWidget);
    expect(find.text('sqrt(144)'), findsWidgets);
    expect(find.text('= 12'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets(
      'HomeScreen preserves BouncingScrollPhysics, respects cutout viewPadding, settles safely at top, and refreshes live data on pull-to-refresh',
      (WidgetTester tester) async {
    int fxRefreshCalls = 0;
    CurrencyRateService().resetForTest();
    CurrencyRateService().customFetcherForTest = () async {
      fxRefreshCalls++;
      return {'USD': 1.0, 'INR': 86.50};
    };
    addTearDown(() => CurrencyRateService().resetForTest());

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(390, 844),
          padding: EdgeInsets.zero,
          viewPadding: EdgeInsets.only(top: 44.0, bottom: 24.0),
        ),
        child: MaterialApp(
          home: HomeScreen(
            theme: darkTheme,
            onThemeChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    final scrollFinder = find.byType(CustomScrollView).first;
    final scrollView = tester.widget<CustomScrollView>(scrollFinder);
    expect(scrollView.physics, isA<AlwaysScrollableScrollPhysics>());
    expect(scrollView.physics?.parent, isA<BouncingScrollPhysics>());

    final headerFinder = find.byKey(const ValueKey<String>('home_blurred_header'));
    final heroFinder = find.byKey(const ValueKey<String>('home_hero_clock_card'));
    expect(tester.getRect(headerFinder).top, closeTo(0.0, 1.0));
    // Clock/hero card must rest safely below the 44px cutout inset + header controls
    expect(tester.getRect(heroFinder).top, closeTo(44.0 + 92.0, 0.5));
    expect(find.text('\$1 = ₹84.38'), findsOneWidget);

    // Small upward nudge inside the partial-overlap band settles cleanly back to exact top alignment
    await tester.drag(scrollFinder, const Offset(0, -42));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(headerFinder).top, closeTo(0.0, 1.0));
    expect(tester.getRect(heroFinder).top, closeTo(44.0 + 92.0, 0.5));

    // Intentional fast downward scroll from 0.0 still scrolls freely past the snap band
    await tester.fling(scrollFinder, const Offset(0, -420), 2200);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.getRect(heroFinder).top, lessThan(0.0));

    // Fling back up fast into top overscroll bounce (verify bounciness is still active)
    await tester.fling(scrollFinder, const Offset(0, 1100), 2800);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(scrollView.controller!.position.pixels, lessThan(0.0));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 450));

    expect(tester.getRect(headerFinder).top, closeTo(0.0, 1.0));
    expect(tester.getRect(heroFinder).top, closeTo(44.0 + 92.0, 0.5));

    // Rapid scroll down then immediately fling up hard into top bounce
    await tester.drag(scrollFinder, const Offset(0, -320));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.fling(scrollFinder, const Offset(0, 900), 3200);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 850));
    await tester.pump(const Duration(milliseconds: 450));
    expect(tester.getRect(headerFinder).top, closeTo(0.0, 1.0));
    expect(tester.getRect(heroFinder).top, closeTo(44.0 + 92.0, 0.5));

    // Pull down at the top edge to trigger pull-to-refresh
    expect(find.byKey(const ValueKey<String>('home_pull_to_refresh')), findsOneWidget);
    await tester.drag(scrollFinder, const Offset(0, 260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 400));

    expect(fxRefreshCalls, greaterThanOrEqualTo(1));
    expect(find.text('\$1 = ₹86.50'), findsOneWidget);
    expect(tester.getRect(heroFinder).top, closeTo(44.0 + 92.0, 0.5));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets(
      'HomeScreen Settings SVG icon shows green when online, red when offline, and blue when an app update is available',
      (WidgetTester tester) async {
    AppUpdateService().resetForTest();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const netMethodChannel = MethodChannel('com.tooler.tooler/network_speed');
    const netEventChannel = EventChannel('com.tooler.tooler/network_status_events');
    const updaterChannel = MethodChannel('com.tooler.tooler/app_updater');

    bool mockOnline = true;
    bool mockUpdateAvailable = false;
    messenger.setMockMethodCallHandler(netMethodChannel, (MethodCall call) async {
      if (call.method == 'isDeviceOnline') return mockOnline;
      return null;
    });
    messenger.setMockMethodCallHandler(updaterChannel, (MethodCall call) async {
      if (call.method == 'checkForUpdate') {
        return <String, dynamic>{
          'ok': true,
          'currentVersionName': '1.0.71',
          'currentVersionCode': 43010,
          'remoteVersionName': mockUpdateAvailable ? '1.0.99' : '1.0.71',
          'remoteVersionCode': mockUpdateAvailable ? 99999 : 43010,
          'updateAvailable': mockUpdateAvailable,
        };
      }
      return null;
    });
    messenger.setMockStreamHandler(
      netEventChannel,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          events.success(mockOnline);
        },
      ),
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(netMethodChannel, null);
      messenger.setMockMethodCallHandler(updaterChannel, null);
      messenger.setMockStreamHandler(netEventChannel, null);
      AppUpdateService().resetForTest();
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    final iconFinder = find.byKey(const ValueKey<String>('home_settings_status_icon'));
    expect(iconFinder, findsOneWidget);

    var icon = tester.widget<SettingsStatusSvgIcon>(iconFinder);
    expect(icon.isOnline, isTrue);
    expect(icon.hasUpdate, isFalse);

    // Push live offline event through the EventChannel
    mockOnline = false;
    final ByteData offlineEvent =
        const StandardMethodCodec().encodeSuccessEnvelope(false);
    await messenger.handlePlatformMessage(
      netEventChannel.name,
      offlineEvent,
      (_) {},
    );
    await tester.pump(const Duration(milliseconds: 300));

    icon = tester.widget<SettingsStatusSvgIcon>(iconFinder);
    expect(icon.isOnline, isFalse);
    expect(icon.hasUpdate, isFalse);

    // Trigger remote update discovery -> Blue takes priority even when offline
    mockUpdateAvailable = true;
    await AppUpdateService().checkForUpdate(fetchRemote: true);
    await tester.pump(const Duration(milliseconds: 300));

    icon = tester.widget<SettingsStatusSvgIcon>(iconFinder);
    expect(icon.hasUpdate, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets(
      'HomeScreen weather pill opens WeatherScreen inside ToolerHoverSheet just like Steps and Currency',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    final weatherPill = find.byKey(const ValueKey<String>('home_weather_pill'));
    expect(weatherPill, findsOneWidget);
    await tester.tap(weatherPill);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 480));

    expect(find.byType(ToolerHoverSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ToolerHoverSheet),
        matching: find.byType(WeatherScreen),
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets(
      'HomeScreen clock bar remembers last Currency Converter pair and persists across reload',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    CurrencyRateService().resetForTest();
    addTearDown(() => CurrencyRateService().resetForTest());

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('\$1 = ₹84.38'), findsOneWidget);

    // Open Currency Converter from the home clock bar pill
    await tester.tap(find.byKey(const ValueKey<String>('home_currency_pill')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 480));
    expect(find.byType(CurrencyScreen), findsOneWidget);

    // Pick EUR as the source currency
    await tester.tap(find.text('USD').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Euro'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(CurrencyRateService().fromCurrency, 'EUR');
    expect(CurrencyRateService().toCurrency, 'INR');

    // Swap currencies inside Currency Converter -> INR to EUR
    await tester.tap(find.byTooltip('Swap Currencies'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(CurrencyRateService().fromCurrency, 'INR');
    expect(CurrencyRateService().toCurrency, 'EUR');

    // Close sheet and verify Home clock bar immediately reflects INR -> EUR
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final expectedInrToEur = CurrencyRateService().rateFor('INR', 'EUR');
    expect(
      find.text('₹1 = €${expectedInrToEur.toStringAsFixed(4)}'),
      findsOneWidget,
    );

    // Simulate fresh app restart -> reloads persisted pair from SharedPreferences
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    CurrencyRateService().resetForTest();
    expect(CurrencyRateService().fromCurrency, 'USD');

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));
    expect(CurrencyRateService().fromCurrency, 'INR');
    expect(CurrencyRateService().toCurrency, 'EUR');
    expect(
      find.text('₹1 = €${expectedInrToEur.toStringAsFixed(4)}'),
      findsOneWidget,
    );

    // Same-symbol pairs (JPY vs CNY, both ¥) show currency codes to avoid ambiguity
    await CurrencyRateService().setSelectedPair(
      fromCurrency: 'JPY',
      toCurrency: 'CNY',
    );
    await tester.pump(const Duration(milliseconds: 120));
    final expectedJpyToCny = CurrencyRateService().rateFor('JPY', 'CNY');
    expect(
      find.text('1 JPY = ${expectedJpyToCny.toStringAsFixed(4)} CNY'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets(
      'HomeScreen pull-to-refresh shows upgraded top pill with zero mini spinners on clock pills',
      (WidgetTester tester) async {
    final fetchCompleter = Completer<Map<String, double>?>();
    CurrencyRateService().resetForTest();
    CurrencyRateService().customFetcherForTest = () => fetchCompleter.future;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const netMethodChannel = MethodChannel('com.tooler.tooler/network_speed');
    messenger.setMockMethodCallHandler(netMethodChannel, (call) async {
      if (call.method == 'isDeviceOnline') return true;
      return null;
    });
    addTearDown(() {
      if (!fetchCompleter.isCompleted) fetchCompleter.complete(null);
      messenger.setMockMethodCallHandler(netMethodChannel, null);
      CurrencyRateService().resetForTest();
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    final gesture = await tester.startGesture(const Offset(195, 320));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 240));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    // While armed at the top, indicator is visible with zero text labels
    expect(find.byKey(const ValueKey<String>('home_refresh_pill')), findsOneWidget);
    expect(find.text('Pull to refresh'), findsNothing);
    expect(find.text('Release to refresh'), findsNothing);

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));

    // While actively fetching, indicator spins cleanly with zero words and no pill spinners
    expect(CurrencyRateService().isFetching, isTrue);
    expect(find.text('Refreshing...'), findsNothing);
    expect(find.text('Updated'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('home_weather_pill')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('home_currency_pill')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );

    fetchCompleter.complete({'USD': 1.0, 'INR': 87.25});
    for (int i = 0; i < 15 && find.byKey(const ValueKey<String>('done_icon')).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(find.byKey(const ValueKey<String>('done_icon')), findsOneWidget);
    expect(find.text('Updated'), findsNothing);
    expect(find.text('\$1 = ₹87.25'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 850));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets(
      'Home Layout sheet supports drag handles, removes captions, switches Digital/Analog, and toggles HomeScreen hero pills',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await StorageService().saveHomeClockConfigMap({
      'style': 'analog',
      'showWeather': false,
      'showSteps': true,
      'showCurrency': false,
      'dialMarkers': 'roman',
      'showDayWindow': true,
      'showDateWindow': true,
      'windowPosition': '3oclock',
      'showDayNightPhase': true,
    });

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    // Weather and Currency pills hidden, Steps pill kept, Analog dial rendered
    expect(find.byKey(const ValueKey<String>('home_weather_pill')), findsNothing);
    expect(find.byKey(const ValueKey<String>('home_currency_pill')), findsNothing);
    expect(find.byKey(const ValueKey<String>('home_steps_pill')), findsOneWidget);
    expect(find.byType(ToolerClockWidgetPreview), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomizeHomeSheet(
            theme: darkTheme,
            tools: const [
              HomeToolEntry(
                id: 'calc',
                title: 'Calculator',
                iconType: 'calc',
                category: 'Calculate',
              ),
              HomeToolEntry(
                id: 'notes',
                title: 'Notes',
                iconType: 'notes',
                category: 'Organize',
              ),
            ],
            initialConfig: const HomeLayoutConfig(
              order: ['calc', 'notes'],
              hiddenIds: [],
              pinnedIds: [],
              recentIds: [],
              clockConfig: HomeClockConfig(style: 'analog'),
            ),
            defaultOrder: const ['calc', 'notes'],
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey('home_clock_analog_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_clock_analog_panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('drag_handle_calc')), findsOneWidget);
    expect(find.byKey(const ValueKey('drag_handle_notes')), findsOneWidget);
    // Row category captions removed
    expect(find.text('Calculate'), findsNothing);
    expect(find.text('Organize'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });
}
