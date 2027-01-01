import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/settings_screen.dart';
import 'package:tooler/services/app_update_service.dart';
import 'package:tooler/services/security_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  final launchedUrls = <String>[];

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    launchedUrls.clear();
    SecurityService().resetForTest();
    SharedPreferences.setMockInitialValues({});
    AppUpdateService().resetForTest();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/widget_sync'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/app_updater'),
      (_) async => {
        'ok': true,
        'versionName': '1.0.74',
        'versionCode': 43013,
        'currentVersionName': '1.0.74',
        'currentVersionCode': 43013,
        'remoteVersionName': '1.0.74',
        'remoteVersionCode': 43013,
        'updateAvailable': false,
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/app_updater_events'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        if (call.method == 'launch' || call.method == 'launchUrl') {
          final args = call.arguments;
          if (args is Map && args['url'] != null) {
            launchedUrls.add(args['url'].toString());
          }
          return true;
        }
        return true;
      },
    );
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/widget_sync'),
      null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/app_updater'),
      null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/app_updater_events'),
      null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      null,
    );
  });

  testWidgets(
      'SettingsScreen hides all row captions, removes Play Protect wording, moves backup solely under Security & Data Shield, and orders About Developer links',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
          onOpenCustomizeHome: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    // Top-half captions removed
    expect(find.text('Midnight Obsidian'), findsNothing);
    expect(find.text('Clean Pure White'), findsNothing);
    expect(
      find.text('4×1 Bar, Weather, Clock, Steps, Tasks & Tally'),
      findsNothing,
    );
    expect(
      find.text('Pin quick-launch items, hide or reorder tools'),
      findsNothing,
    );

    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Security & Data Shield'),
      260,
      scrollable: scrollable,
    );
    await tester.pump(const Duration(milliseconds: 120));

    // Feedback, Security & Developer captions + Play Protect word removed
    expect(
      find.text('Timers, Stopwatch, Clock, Tasks, Tally, Weather & Steps'),
      findsNothing,
    );
    expect(
      find.text('SHA-256 cryptographic integrity verification'),
      findsNothing,
    );
    expect(
      find.text('Offline AES-256-GCM (.tooler) + V1 compatible'),
      findsNothing,
    );
    expect(find.textContaining('Play Protect'), findsNothing);
    expect(find.textContaining('RSA-2048'), findsNothing);
    expect(find.text('Encrypted Backup & Restore'), findsNothing);
    expect(find.text('Data Protection & Backup'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Legal & Privacy'),
      260,
      scrollable: scrollable,
    );
    await tester.pump(const Duration(milliseconds: 120));

    // Export/Import removed from Legal & Privacy
    expect(find.byKey(const ValueKey('settings_export_tooler_btn')), findsNothing);
    expect(find.byKey(const ValueKey('settings_import_tooler_btn')), findsNothing);
    expect(find.text('Export Encrypted Backup (.tooler)'), findsNothing);
    expect(find.text('Import / Restore Backup (.tooler)'), findsNothing);

    // About Developer row has no caption
    expect(find.text('Ayush Harinkhede'), findsNothing);

    // Scroll back to About Developer and open dialog
    final aboutBtn = find.byKey(const ValueKey('settings_about_developer_btn'));
    await tester.scrollUntilVisible(aboutBtn, -220, scrollable: scrollable);
    await tester.ensureVisible(aboutBtn);
    await tester.tap(aboutBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final mailBtn = find.byKey(const ValueKey('about_dev_mail_btn'));
    final githubBtn = find.byKey(const ValueKey('about_dev_github_btn'));
    final linkedinBtn = find.byKey(const ValueKey('about_dev_linkedin_btn'));
    final instagramBtn = find.byKey(const ValueKey('about_dev_instagram_btn'));

    expect(mailBtn, findsOneWidget);
    expect(githubBtn, findsOneWidget);
    expect(linkedinBtn, findsOneWidget);
    expect(instagramBtn, findsOneWidget);

    // Strict left-to-right order: Mail -> GitHub -> LinkedIn -> Instagram
    expect(
      tester.getCenter(mailBtn).dx,
      lessThan(tester.getCenter(githubBtn).dx),
    );
    expect(
      tester.getCenter(githubBtn).dx,
      lessThan(tester.getCenter(linkedinBtn).dx),
    );
    expect(
      tester.getCenter(linkedinBtn).dx,
      lessThan(tester.getCenter(instagramBtn).dx),
    );

    // Tapping each launches exact target URI
    await tester.tap(mailBtn);
    await tester.pump();
    await tester.tap(githubBtn);
    await tester.pump();
    await tester.tap(linkedinBtn);
    await tester.pump();
    await tester.tap(instagramBtn);
    await tester.pump();

    expect(launchedUrls, [
      'mailto:ayushharinkhere2005@gmail.com',
      'https://github.com/AyushHarinkhede',
      'https://www.linkedin.com/in/ayush-harinkhede-2280992b2?utm_source=share_via&utm_content=profile&utm_medium=member_android',
      'https://www.instagram.com/ayush.harinkhede_?gwpx=ZWUxNXM0MGd3ZmNu',
    ]);

    // Open Donate hover page from About Developer popup and verify privacy
    final donateBtn = find.byKey(const ValueKey('about_dev_donate_btn'));
    await tester.ensureVisible(donateBtn);
    await tester.tap(donateBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.text('Thank you for using Tooler', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('aayushharinkhede@sbi'), findsNothing);
    expect(find.textContaining('@sbi'), findsNothing);
    expect(find.textContaining('SBI'), findsNothing);

    // Rate 5 stars card shows Coming soon on Play Store
    final rateCard = find.byKey(const ValueKey('donate_rate_playstore_btn'));
    await tester.ensureVisible(rateCard);
    await tester.tap(rateCard);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Coming soon on Play Store'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Tapping coffee tier opens styled QR popup with PAY button and no raw payee handle
    expect(find.text('MOST LOVED'), findsNothing);
    final loveTier = find.byKey(const ValueKey('donate_tier_love'));
    final coffeeTier = find.byKey(const ValueKey('donate_tier_coffee'));
    expect(loveTier, findsOneWidget);
    expect(coffeeTier, findsOneWidget);
    expect(
      tester.getTopLeft(loveTier).dy,
      lessThan(tester.getTopLeft(coffeeTier).dy),
    );
    await tester.ensureVisible(coffeeTier);
    await tester.tap(coffeeTier);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final qrCardFinder = find.byKey(const ValueKey('donate_qr_card'));
    expect(qrCardFinder, findsOneWidget);
    final qrBox =
        tester.widget<Container>(qrCardFinder).decoration as BoxDecoration;
    expect(qrBox.color, isNot(Colors.white));
    expect(find.byKey(const ValueKey('donate_qr_pay_btn')), findsOneWidget);
    expect(find.textContaining('aayushharinkhede@sbi'), findsNothing);
    expect(find.textContaining('SBI'), findsNothing);

    // Pop QR back to Donate and verify GitHub Sponsor checkout link (minimum amount)
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final sponsorBtn = find.byKey(const ValueKey('donate_github_sponsor_btn'));
    await tester.ensureVisible(sponsorBtn);
    await tester.tap(sponsorBtn);
    await tester.pump();
    expect(
      launchedUrls,
      contains(
        'https://github.com/sponsors/AyushHarinkhede/sponsorships?preview=false&frequency=one-time&amount=1',
      ),
    );

    // Pop Donate -> About Developer back to Settings
    nav.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    nav.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // Verify renamed Sounds & Alerts section & red Restart hover sheet with half-circle gauge
    final soundsTitle = find.text('Sounds & Alerts');
    await tester.scrollUntilVisible(soundsTitle, -260, scrollable: scrollable);
    expect(soundsTitle, findsOneWidget);
    expect(find.text('Feedback & Notifications'), findsNothing);

    final restartTile = find.text('Restart');
    await tester.scrollUntilVisible(restartTile, 260, scrollable: scrollable);
    await tester.ensureVisible(restartTile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Restart to Welcome'), findsNothing);
    await tester.tap(restartTile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('restart_half_circle_gauge')), findsOneWidget);
    expect(find.byKey(const ValueKey('restart_hold_target')), findsOneWidget);
    expect(find.text('Hold 5 sec'), findsOneWidget);
    nav.pop(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // Scroll back to Data Protection & Backup and verify sheet opens cleanly
    final backupBtn = find.byKey(const ValueKey('settings_backup_restore_btn'));
    await tester.scrollUntilVisible(backupBtn, -220, scrollable: scrollable);
    await tester.ensureVisible(backupBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(backupBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(
      find.byKey(const ValueKey('backup_integrity_status_card')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('backup_verify_integrity_btn')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('backup_mode_replace')), findsOneWidget);
    expect(find.byKey(const ValueKey('backup_mode_merge')), findsOneWidget);
    expect(find.byKey(const ValueKey('backup_preview_btn')), findsOneWidget);
  });

  testWidgets(
      'SettingsScreen exposes Setup floating window entry that opens the native guide',
      (WidgetTester tester) async {
    int guideCalls = 0;
    const pipChannel = MethodChannel('com.tooler.tooler/floating_calc');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pipChannel, (call) async {
      if (call.method == 'openOverlayPermissionGuide') {
        guideCalls++;
        return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(pipChannel, null));

    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
          onOpenCustomizeHome: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    final scrollable = find.byType(Scrollable).first;
    final setupBtn =
        find.byKey(const ValueKey('settings_setup_floating_window_btn'));
    await tester.scrollUntilVisible(setupBtn, 240, scrollable: scrollable);
    await tester.ensureVisible(setupBtn);
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Setup floating window'), findsOneWidget);
    await tester.tap(setupBtn);
    await tester.pump();
    expect(guideCalls, equals(1));
  });

  testWidgets(
      'SettingsScreen always shows app version (v1.0.79 fallback and live OS override)',
      (WidgetTester tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/app_updater'),
      (_) async => null,
    );

    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
          onOpenCustomizeHome: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    final scrollable = find.byType(Scrollable).first;
    final footerFinder =
        find.byKey(const ValueKey('settings_footer_version_text'));
    await tester.scrollUntilVisible(footerFinder, 280, scrollable: scrollable);
    await tester.ensureVisible(footerFinder);
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Version 1.0.79 (Build 43018)'), findsOneWidget);
    expect(find.text('v1.0.79'), findsOneWidget);

    final aboutBtn = find.byKey(const ValueKey('settings_about_developer_btn'));
    await tester.scrollUntilVisible(aboutBtn, -220, scrollable: scrollable);
    await tester.ensureVisible(aboutBtn);
    await tester.tap(aboutBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('v1.0.79 (43018) • Tooler Master Edition'),
      findsOneWidget,
    );

    // Pop About Developer and verify live OS version overrides fallback reactively
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    messenger.setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/app_updater'),
      (call) async {
        if (call.method == 'getCurrentVersionInfo') {
          return {
            'versionName': '1.0.79',
            'versionCode': 43018,
            'canInstallPackages': true,
          };
        }
        return {'ok': true, 'currentVersionName': '1.0.80', 'currentVersionCode': 43019};
      },
    );
    await AppUpdateService().checkForUpdate();
    await tester.pump();
    expect(find.text('Version 1.0.80 (Build 43019)'), findsOneWidget);
    expect(find.text('v1.0.80'), findsOneWidget);
  });

  testWidgets(
      'App Data Tamper Protection removes RSA caption and syncs native shield toggle',
      (WidgetTester tester) async {
    final shieldCalls = <bool>[];
    const secChannel = MethodChannel('com.tooler.tooler/security_scan');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(secChannel, (call) async {
      if (call.method == 'setAppShieldEnabled') {
        final args = call.arguments as Map?;
        final enabled = args?['enabled'] == true;
        shieldCalls.add(enabled);
        return {
          'shieldEnabled': enabled,
          'flagSecureActive': enabled,
        };
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(secChannel, null));

    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
          onOpenCustomizeHome: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    final scrollable = find.byType(Scrollable).first;
    final label = find.text('App Data Tamper Protection');
    await tester.scrollUntilVisible(label, 260, scrollable: scrollable);
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.textContaining('RSA-2048'), findsNothing);
    expect(find.textContaining('Zero Cloud Leaks'), findsNothing);
    expect(find.textContaining('Encrypted App Sandbox'), findsNothing);

    final rowFinder = find.ancestor(
      of: label,
      matching: find.byType(Row),
    );
    final switchFinder = find.descendant(
      of: rowFinder.last,
      matching: find.byType(Switch),
    );
    expect(switchFinder, findsOneWidget);

    await tester.tap(switchFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(shieldCalls, [false]);
    expect(SecurityService().tamperProtectionEnabled, isFalse);

    await tester.tap(switchFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(shieldCalls, [false, true]);
    expect(SecurityService().tamperProtectionEnabled, isTrue);

    // Path sanitization hardening checks
    final sec = SecurityService();
    expect(sec.isSandboxedPath('/data/user/0/com.tooler.tooler/files/vault'), isTrue);
    expect(sec.isSandboxedPath('../etc/passwd'), isFalse);
    expect(sec.isSandboxedPath('/data/%2e%2e/secret'), isFalse);
    expect(sec.isSandboxedPath('safe\u0000evil'), isFalse);
    expect(sec.isSandboxedPath('/proc/self/mem'), isFalse);
    expect(sec.isSandboxedPath('/data/local/tmp/x'), isFalse);
    expect(sec.isSandboxedPath(r'a\b\c'), isFalse);
  });

  testWidgets(
      'Privacy Policy and Terms dialogs disclose App Data Tamper Protection shield & strict policy rules',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
          onOpenCustomizeHome: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    final scrollable = find.byType(Scrollable).first;
    final privacyTile = find.text('Privacy Policy');
    await tester.scrollUntilVisible(privacyTile, 260, scrollable: scrollable);
    await tester.ensureVisible(privacyTile);
    await tester.tap(privacyTile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('2 January 2027'), findsOneWidget);
    expect(find.textContaining('FLAG_SECURE'), findsWidgets);
    expect(find.textContaining('software-lens'), findsWidgets);
    expect(find.textContaining('In-App Copy/Paste'), findsWidgets);
    await tester.tap(find.text('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final termsTile = find.text('Terms & Conditions');
    await tester.scrollUntilVisible(termsTile, 120, scrollable: scrollable);
    await tester.ensureVisible(termsTile);
    await tester.tap(termsTile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Strict Acceptable Use'), findsOneWidget);
    expect(find.textContaining('App Data Tamper Protection'), findsWidgets);
    await tester.tap(find.text('Understood'));
    await tester.pump();
  });
}
