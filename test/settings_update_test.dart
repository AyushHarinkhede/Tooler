import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/settings_screen.dart';
import 'package:tooler/services/app_update_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  const methodChannel = MethodChannel('com.tooler.tooler/app_updater');
  const eventsChannel = EventChannel('com.tooler.tooler/app_updater_events');
  const eventsMethodChannel =
      MethodChannel('com.tooler.tooler/app_updater_events');

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppUpdateService().resetForTest();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, null);
  });

  Future<void> emitUpdaterEvent(
      WidgetTester tester, Map<String, dynamic> event) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      eventsChannel.name,
      const StandardMethodCodec().encodeSuccessEnvelope(event),
      (_) {},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
  }

  testWidgets(
      'SettingsScreen renders Update App right before Legal & Privacy with Update button and Warning Hover Page',
      (WidgetTester tester) async {
    bool startUpdateCalled = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      methodChannel,
      (MethodCall call) async {
        if (call.method == 'startUpdate') {
          startUpdateCalled = true;
          return true;
        }
        if (call.method == 'canInstallUnknownPackages') {
          return true;
        }
        return null;
      },
    );

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 150));

    final mainScrollable = find.byType(Scrollable).first;
    final updateTitleFinder = find.text('Update App');
    await tester.scrollUntilVisible(
      updateTitleFinder,
      250,
      scrollable: mainScrollable,
    );
    await tester.pump(const Duration(milliseconds: 100));

    final legalTitleFinder = find.text('Legal & Privacy');
    await tester.scrollUntilVisible(
      legalTitleFinder,
      180,
      scrollable: mainScrollable,
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(updateTitleFinder, findsOneWidget);
    expect(legalTitleFinder, findsOneWidget);
    expect(
      tester.getTopLeft(updateTitleFinder).dy,
      lessThan(tester.getTopLeft(legalTitleFinder).dy),
    );

    // Update button opens Warning Hover Page
    final updateBtnFinder = find.text('Update');
    expect(updateBtnFinder, findsOneWidget);
    await tester.ensureVisible(updateBtnFinder);
    await tester.tap(updateBtnFinder);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Update App Warning'), findsOneWidget);
    expect(find.textContaining('AyushHarinkhede/Tooler'), findsOneWidget);
    expect(find.text('Download & Update'), findsOneWidget);

    // Confirming starts GitHub APK download with progress numbers & loading animation
    await tester.tap(find.text('Download & Update'));
    await tester.pump(const Duration(milliseconds: 150));

    expect(startUpdateCalled, isTrue);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('%'), findsOneWidget);
    expect(AppUpdateService().isBusy, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'Update App displays remote GitHub version & APK size, animates download progress bar with speed/ETA, verifies APK, and launches installer',
      (WidgetTester tester) async {
    bool cancelCalled = false;
    bool installCalled = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      switch (call.method) {
        case 'getCurrentVersionInfo':
          return {
            'versionName': '1.0.48',
            'versionCode': 40001,
            'canInstallPackages': true,
          };
        case 'checkForUpdate':
          return {
            'ok': true,
            'currentVersionName': '1.0.48',
            'currentVersionCode': 40001,
            'remoteVersionName': '1.0.49',
            'remoteVersionCode': 40002,
            'totalBytes': 52335614, // 52.34 MB decimal
            'commitSha': 'abc1234',
            'sourceLabel': 'main/Tooler.apk',
            'updateAvailable': true,
          };
        case 'startUpdate':
          return true;
        case 'cancelUpdate':
          cancelCalled = true;
          return true;
        case 'launchPendingInstall':
          installCalled = true;
          return true;
        case 'canInstallUnknownPackages':
          return true;
        default:
          return null;
      }
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Update App'),
      250,
      scrollable: mainScrollable,
    );
    await tester.pump(const Duration(milliseconds: 150));

    // Version & exact decimal APK Size fetched from GitHub repo metadata
    expect(find.text('v1.0.48 → v1.0.49'), findsOneWidget);
    expect(find.text('APK Size: 52.34 MB • #abc1234'), findsOneWidget);

    // Warning dialog also displays remote version & APK size
    await tester.ensureVisible(find.text('Update'));
    await tester.tap(find.text('Update'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Latest v1.0.49  •  APK Size: 52.34 MB'), findsOneWidget);

    await tester.tap(find.text('Download & Update'));
    await tester.pump(const Duration(milliseconds: 150));

    // Animated progress dashboard + bar + percentage + APK size + speed/ETA
    expect(
      find.byKey(const ValueKey('update_linear_progress_bar')),
      findsOneWidget,
    );

    await emitUpdaterEvent(tester, {
      'status': 'downloading',
      'progress': 0.64,
      'receivedBytes': 33494793,
      'totalBytes': 52335614,
      'speedBytesPerSec': 4000000,
      'etaSeconds': 4,
      'message': 'Downloading Tooler.apk from GitHub...',
    });

    expect(find.text('Downloading Tooler.apk'), findsOneWidget);
    expect(find.text('64%'), findsOneWidget);
    expect(find.text('APK Size: 33.49 / 52.34 MB'), findsOneWidget);
    expect(find.text('4.0 MB/s • ~4s left'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    expect(find.text('Verify'), findsOneWidget);
    expect(find.text('Install'), findsOneWidget);

    // Verifying stage event
    await emitUpdaterEvent(tester, {
      'status': 'verifying',
      'progress': 1.0,
      'receivedBytes': 52335614,
      'totalBytes': 52335614,
      'message': 'Verifying APK signature & package manifest...',
    });
    expect(find.text('Verifying APK Package'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);

    // Ready stage shows Install Update & launches installer on tap
    await emitUpdaterEvent(tester, {
      'status': 'ready',
      'progress': 1.0,
      'receivedBytes': 52335614,
      'totalBytes': 52335614,
      'remoteVersionName': '1.0.49',
      'message': 'Verified v1.0.49 • Launching Android Installer...',
    });
    expect(find.text('Install Update'), findsOneWidget);
    expect(find.text('APK Size: 52.34 MB • #abc1234'), findsOneWidget);

    await tester.tap(find.text('Install Update'));
    await tester.pump();
    expect(installCalled, isTrue);

    // Test cancel button during downloading
    await emitUpdaterEvent(tester, {
      'status': 'downloading',
      'progress': 0.25,
      'receivedBytes': 13083903,
      'totalBytes': 52335614,
      'speedBytesPerSec': 2000000,
      'etaSeconds': 18,
      'message': 'Downloading Tooler.apk...',
    });
    await tester.tap(find.byKey(const ValueKey('update_cancel_btn')));
    await tester.pump();
    expect(cancelCalled, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'AppUpdateService never advertises an older remote versionCode as an installable update',
      (WidgetTester tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == 'getCurrentVersionInfo') {
        return {
          'versionName': '1.0.48',
          'versionCode': 40001,
          'canInstallPackages': true,
        };
      }
      if (call.method == 'checkForUpdate') {
        return {
          'ok': true,
          'currentVersionName': '1.0.48',
          'currentVersionCode': 40001,
          'remoteVersionName': '1.0.49',
          'remoteVersionCode': 36003,
          'totalBytes': 52342750,
          'commitSha': 'e3ee19e',
          'sourceLabel': 'main/Tooler.apk',
          'updateAvailable': false,
        };
      }
      return null;
    });

    final service = AppUpdateService();
    await service.checkForUpdate();
    expect(service.updateAvailable, isFalse);

    await emitUpdaterEvent(tester, {
      'status': 'ready',
      'progress': 1.0,
      'receivedBytes': 52342750,
      'totalBytes': 52342750,
      'currentVersionName': '1.0.48',
      'currentVersionCode': 40001,
      'remoteVersionName': '1.0.49',
      'remoteVersionCode': 36003,
      'message': 'Checked remote',
    });
    expect(service.updateAvailable, isFalse);
  });
}
