import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/home_screen.dart';
import 'package:tooler/screens/settings_screen.dart';
import 'package:tooler/screens/widget_settings_screen.dart';
import 'package:tooler/services/app_update_service.dart';
import 'package:tooler/services/sos_service.dart';
import 'package:tooler/services/storage_service.dart';
import 'package:tooler/services/weather_telemetry_service.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/widgets_3d/app_update_hover_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.sky,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppUpdateService().resetForTest();
    AppUpdateHoverModal.resetForTest();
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
      (call) async => {'countryCode': 'IN', 'countryName': 'India'},
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/app_updater'),
      (call) async {
        if (call.method == 'getInstalledInfo') {
          return {'versionName': '1.0.69', 'versionCode': 43008};
        }
        if (call.method == 'checkForUpdate') {
          return {
            'ok': true,
            'status': 'idle',
            'currentVersionName': '1.0.69',
            'currentVersionCode': 43008,
            'remoteVersionName': '1.0.69',
            'remoteVersionCode': 43008,
            'updateAvailable': false,
          };
        }
        return null;
      },
    );
  });

  tearDown(() {
    SosService().resetCacheForTest();
    WeatherTelemetryService().cancelSyncTimerForTest();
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
      const MethodChannel('com.tooler.tooler/app_updater'),
      null,
    );
  });

  test('ToolerTokens.onColor picks highest-contrast WCAG foreground for every accent', () {
    const darkInk = Color(0xFF0E0E11);
    for (final accent in ToolerAccent.values) {
      final fg = ToolerTokens.onColor(accent.swatchColor);
      final ratio = ToolerTokens.contrastRatio(accent.swatchColor, fg);
      final other = fg == Colors.white ? darkInk : Colors.white;
      final otherRatio = ToolerTokens.contrastRatio(accent.swatchColor, other);
      expect(ratio, greaterThanOrEqualTo(otherRatio));
      expect(ratio, greaterThanOrEqualTo(4.4),
          reason: '${accent.displayName} contrast ratio was $ratio');
    }
  });

  test('WeatherTelemetryData.formattedLocation formats consistently', () {
    final base = WeatherTelemetryData.defaultData();
    expect(base.formattedLocation, 'Live Location');

    final indore = WeatherTelemetryData(
      city: 'Indore',
      country: 'IN',
      temperatureC: base.temperatureC,
      apparentTempC: base.apparentTempC,
      weatherCode: base.weatherCode,
      isDay: base.isDay,
      condition: base.condition,
      aqi: base.aqi,
      aqiStatus: base.aqiStatus,
      aqiColor: base.aqiColor,
      humidity: base.humidity,
      windSpeedKmH: base.windSpeedKmH,
      uvIndex: base.uvIndex,
      pressureHpa: base.pressureHpa,
      pm25: base.pm25,
      pm10: base.pm10,
      sunriseToday: base.sunriseToday,
      sunsetToday: base.sunsetToday,
      dailyList: base.dailyList,
      hourlyList: base.hourlyList,
      moonPhase: base.moonPhase,
      lastSync: base.lastSync,
    );
    expect(indore.formattedLocation, 'Indore, IN');
    expect(indore.sourceLabel(isManual: false), 'Open-Meteo Live');
    expect(indore.sourceLabel(isManual: true), 'Selected City');
  });

  testWidgets('AppUpdateHoverModal avoids showing 0% when Up to Date', (tester) async {
    await AppUpdateService().checkForUpdate(fetchRemote: true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppUpdateHoverModal(theme: darkTheme),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Up to Date'), findsOneWidget);
    expect(find.text('0%'), findsNothing);
    expect(find.text('Installed'), findsOneWidget);
    expect(find.text('APK Size'), findsNothing);
    expect(find.text('Check Again'), findsOneWidget);
  });

  testWidgets('SettingsScreen and WidgetSettingsScreen use WCAG onColor on bright yellow accent',
      (tester) async {
    final yellowTheme = StationeryTheme.custom(
      isDark: true,
      accent: ToolerAccent.yellow,
    );
    final expectedFg = ToolerTokens.onColor(yellowTheme.primary);
    expect(expectedFg, isNot(Colors.white));

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          theme: yellowTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 220));
    final updateTrigger = find.byKey(const ValueKey('update_action_hover_trigger'));
    await tester.scrollUntilVisible(updateTrigger, 260, scrollable: find.byType(Scrollable).first);
    await tester.pump(const Duration(milliseconds: 120));
    final updateText = tester.widget<Text>(
      find.descendant(of: updateTrigger, matching: find.text('Update')),
    );
    expect(updateText.style?.color, expectedFg);

    await tester.pumpWidget(
      MaterialApp(
        home: WidgetSettingsScreen(theme: yellowTheme),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    final selectedBarLabel = tester.widget<Text>(find.text('Quick Bar').last);
    expect(selectedBarLabel.style?.color, expectedFg);
  });

  testWidgets('HomeScreen shows inline unit conversion card and pinned/hidden layout',
      (tester) async {
    await StorageService().savePinnedToolIds(['weather']);
    await StorageService().saveHiddenToolIds(['radio']);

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

    // Pinned/recent strip is removed from HomeScreen and hidden tool remains absent from default grid
    expect(find.byKey(const ValueKey('home_pinned_recent_strip')), findsNothing);
    expect(find.byKey(const ValueKey('quick_chip_weather')), findsNothing);
    expect(find.byKey(const ValueKey('tool_card_radio')), findsNothing);

    // Search unit conversion renders inline card
    await tester.enterText(find.byType(TextField), '5 km to mi');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('home_search_unit_card')), findsOneWidget);
    expect(find.text('= 3.107 mi'), findsOneWidget);

    // Hidden tool remains discoverable via Search
    await tester.enterText(find.byType(TextField), 'radio');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('tool_card_radio')), findsOneWidget);

    WeatherTelemetryService().cancelSyncTimerForTest();
  });
}
