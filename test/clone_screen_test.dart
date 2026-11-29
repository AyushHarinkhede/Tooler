import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/models/clone_models.dart';
import 'package:tooler/screens/clone_screen.dart';
import 'package:tooler/services/clone_service.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/widgets_3d/clone_image_cropper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final theme = StationeryTheme.custom(
    isDark: false,
    accent: ToolerAccent.indigo,
  );

  final List<MethodCall> recordedCloneCalls = [];

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    recordedCloneCalls.clear();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/clone'),
      (call) async {
        recordedCloneCalls.add(call);
        if (call.method == 'consumeUpdates') return <dynamic>[];
        if (call.method == 'getCloneReadiness') {
          return {
            'notificationsEnabled': true,
            'canScheduleExactAlarms': true,
            'canUseFullScreenIntent': true,
            'canDrawOverlays': false,
            'hasUsageAccess': false,
            'batteryOptimizationIgnored': false,
            'isRestrictedOverlayLikely': true,
            'sdkInt': 34,
          };
        }
        if (call.method == 'syncCalls' || call.method == 'syncMessages') return true;
        if (call.method == 'triggerCallNow' || call.method == 'triggerMessageNow') return true;
        return null;
      },
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/alerts'),
      (call) async {
        if (call.method == 'getAlertPermissionsStatus') {
          return {
            'canScheduleExactAlarms': true,
            'canUseFullScreenIntent': true,
            'canDrawOverlays': true,
            'notificationsEnabled': true,
            'batteryOptimizationIgnored': true,
            'isRestrictedOverlayLikely': false,
            'sdkInt': 34,
          };
        }
        return null;
      },
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/native_sound'),
      (_) async => true,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.tooler.tooler/clone'), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.tooler.tooler/alerts'), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.tooler.tooler/native_sound'), null);
  });

  test('Clone models serialize and restore Google, Apple, Samsung, and Tooler UI styles', () {
    const profile = CloneProfile(
      id: 'p1',
      name: 'Riya',
      phoneNumber: '+91 99887 76655',
      dpPath: '/data/dp.png',
      bgPath: '/data/bg.jpg',
      preferredUi: CloneCallUiStyle.samsung,
      themeMode: 'dark',
      createdAtMs: 1700000000000,
    );
    final restoredProfile = CloneProfile.fromJson(profile.toJson());
    expect(restoredProfile.name, 'Riya');
    expect(restoredProfile.phoneNumber, '+91 99887 76655');
    expect(restoredProfile.dpPath, '/data/dp.png');
    expect(restoredProfile.bgPath, '/data/bg.jpg');
    expect(restoredProfile.preferredUi, CloneCallUiStyle.samsung);
    expect(restoredProfile.themeMode, 'dark');

    const call = CloneScheduledCall(
      id: 'c1',
      profileId: 'p1',
      callerName: 'Riya',
      callerNumber: '+91 99887 76655',
      uiStyle: CloneCallUiStyle.apple,
      deliveryMode: CloneCallDeliveryMode.alwaysFullscreen,
      themeMode: 'light',
      scheduledAtMs: 1700000060000,
    );
    final restoredCall = CloneScheduledCall.fromJson(call.toJson());
    expect(restoredCall.uiStyle, CloneCallUiStyle.apple);
    expect(restoredCall.deliveryMode, CloneCallDeliveryMode.alwaysFullscreen);
    expect(restoredCall.themeMode, 'light');
    expect(restoredCall.isPending, isTrue);

    const msg = CloneScheduledMessage(
      id: 'm1',
      profileId: 'p1',
      senderName: 'Riya',
      senderNumber: '+91 99887 76655',
      messageBody: 'Call me back!',
      uiStyle: CloneCallUiStyle.samsung,
      deliveryMode: CloneMessageDeliveryMode.popupTapFullscreen,
      themeMode: 'dark',
      scheduledAtMs: 1700000090000,
    );
    final restoredMsg = CloneScheduledMessage.fromJson(msg.toJson());
    expect(restoredMsg.messageBody, 'Call me back!');
    expect(restoredMsg.uiStyle, CloneCallUiStyle.samsung);
    expect(restoredMsg.deliveryMode, CloneMessageDeliveryMode.popupTapFullscreen);
    expect(restoredMsg.themeMode, 'dark');
    expect(restoredMsg.isPending, isTrue);
    expect(normalizeCloneThemeMode('invalid'), 'auto');
  });

  test('CloneService syncs native updates and passes isPreview + appIsDark payloads', () async {
    final service = CloneService();
    const call = CloneScheduledCall(
      id: 'call_sync_1',
      profileId: 'p1',
      callerName: 'Mom',
      callerNumber: '+91 98100 11223',
      uiStyle: CloneCallUiStyle.google,
      themeMode: 'light',
      scheduledAtMs: 1700000100000,
    );
    const msg = CloneScheduledMessage(
      id: 'msg_sync_1',
      profileId: 'p1',
      senderName: 'Mom',
      senderNumber: '+91 98100 11223',
      messageBody: 'Dinner ready?',
      uiStyle: CloneCallUiStyle.apple,
      themeMode: 'auto',
      scheduledAtMs: 1700000200000,
    );
    await service.saveAndSyncCalls([call], appIsDark: true);
    await service.saveAndSyncMessages([msg], appIsDark: true);
    await service.triggerMessageNow(msg, isPreview: true, appIsDark: true);

    final msgPreviewCall = recordedCloneCalls.lastWhere(
      (c) => c.method == 'triggerMessageNow',
    );
    final msgPayload = Map<String, dynamic>.from(
      (msgPreviewCall.arguments as Map)['message'] as Map,
    );
    expect(msgPayload['isPreview'], isTrue);
    expect(msgPayload['appIsDark'], isTrue);
    expect(msgPayload['uiStyle'], 'apple');
    expect(msgPayload['themeMode'], 'auto');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/clone'),
      (mc) async {
        if (mc.method == 'consumeUpdates') {
          return [
            {
              'kind': 'call',
              'id': 'call_sync_1',
              'status': 'ended',
              'extraText': '00:42',
            },
            {
              'kind': 'message',
              'id': 'msg_sync_1',
              'status': 'replied',
              'extraText': 'Coming in 10 mins!',
            },
          ];
        }
        return true;
      },
    );

    final snap = await service.loadState();
    expect(snap.calls.single.status, 'ended');
    expect(snap.calls.single.extraNote, '00:42');
    expect(snap.messages.single.status, 'replied');
    expect(snap.messages.single.replyText, 'Coming in 10 mins!');
  });

  testWidgets(
      'CloneScreen shows decluttered assigned feed with icon-only bottom buttons and Live Call/Message + Theme inside edit sheets',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 892));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CloneScreen(theme: theme, service: CloneService()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Decluttered home: no Fake Users, Add User, Live Call UI Preview, or bottom words
    expect(find.textContaining('Permissions (3 missing)'), findsOneWidget);
    expect(find.text('Nothing assigned'), findsOneWidget);
    expect(find.text('Fake Users'), findsNothing);
    expect(find.text('Add User'), findsNothing);
    expect(find.text('Live Call UI Preview'), findsNothing);
    expect(find.text('Fake Call Assign'), findsNothing);
    expect(find.text('Fake Message Assign'), findsNothing);

    // 2. Expand Permissions card and verify Restricted Settings helper is surfaced
    await tester.tap(find.textContaining('Permissions (3 missing)'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('clone_restricted_settings_btn')), findsOneWidget);

    // 3. Bottom dock buttons are icon-only (no Text children inside either button)
    final callAssignBtn = find.byKey(const ValueKey('clone_fake_call_assign_btn'));
    final msgAssignBtn = find.byKey(const ValueKey('clone_fake_message_assign_btn'));
    expect(callAssignBtn, findsOneWidget);
    expect(msgAssignBtn, findsOneWidget);
    expect(find.descendant(of: callAssignBtn, matching: find.byIcon(Icons.call_rounded)), findsOneWidget);
    expect(find.descendant(of: callAssignBtn, matching: find.byType(Text)), findsNothing);
    expect(find.descendant(of: msgAssignBtn, matching: find.byIcon(Icons.chat_bubble_rounded)), findsOneWidget);
    expect(find.descendant(of: msgAssignBtn, matching: find.byType(Text)), findsNothing);

    // 4. Open Fake Call edit sheet -> dialer styles, Auto/Light/Dark theme toggle, Live Call button
    await tester.tap(callAssignBtn);
    await tester.pumpAndSettle();

    expect(find.text('Google'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
    expect(find.text('Samsung'), findsOneWidget);
    expect(find.text('Tooler'), findsOneWidget);
    expect(find.text('Auto'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.byKey(const ValueKey('clone_live_call_btn')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('clone_ui_style_apple')));
    await tester.tap(find.byKey(const ValueKey('clone_ui_style_apple')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('clone_theme_dark')));
    await tester.tap(find.byKey(const ValueKey('clone_theme_dark')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('clone_live_call_btn')));
    await tester.pumpAndSettle();
    final liveCallInv = recordedCloneCalls.lastWhere((c) => c.method == 'triggerCallNow');
    final liveCallMap = Map<String, dynamic>.from((liveCallInv.arguments as Map)['call'] as Map);
    expect(liveCallMap['isPreview'], isTrue);
    expect(liveCallMap['uiStyle'], 'apple');
    expect(liveCallMap['themeMode'], 'dark');

    await tester.tap(find.byKey(const ValueKey('clone_confirm_call_schedule_btn')));
    await tester.pumpAndSettle();
    expect(recordedCloneCalls.any((c) => c.method == 'syncCalls'), isTrue);

    // 5. Open Fake Message edit sheet -> UI selector, Theme toggle, Live Message button
    await tester.tap(msgAssignBtn);
    await tester.pumpAndSettle();

    expect(find.text('Google'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
    expect(find.text('Samsung'), findsOneWidget);
    expect(find.text('Tooler'), findsOneWidget);
    expect(find.text('Smart Auto'), findsOneWidget);
    expect(find.text('Popup -> Full'), findsOneWidget);
    expect(find.text('Notif Only'), findsOneWidget);
    expect(find.byKey(const ValueKey('clone_live_message_btn')), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Message text...'),
      'Reached office, call me in 5 mins',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('clone_ui_style_samsung')));
    await tester.tap(find.byKey(const ValueKey('clone_ui_style_samsung')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('clone_theme_light')));
    await tester.tap(find.byKey(const ValueKey('clone_theme_light')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('clone_live_message_btn')));
    await tester.pumpAndSettle();
    final liveMsgInv = recordedCloneCalls.lastWhere((c) => c.method == 'triggerMessageNow');
    final liveMsgMap = Map<String, dynamic>.from((liveMsgInv.arguments as Map)['message'] as Map);
    expect(liveMsgMap['isPreview'], isTrue);
    expect(liveMsgMap['uiStyle'], 'samsung');
    expect(liveMsgMap['themeMode'], 'light');

    await tester.tap(find.byKey(const ValueKey('clone_confirm_msg_schedule_btn')));
    await tester.pumpAndSettle();

    expect(recordedCloneCalls.any((c) => c.method == 'syncMessages'), isTrue);
    expect(find.text('Reached office, call me in 5 mins'), findsOneWidget);
  });

  testWidgets('CloneImageCropperSheet switches aspect ratios and applies crop',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 892));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    String? returnedPath;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                returnedPath = await CloneImageCropperSheet.show(
                  context,
                  imagePath: 'nonexistent_sample.png',
                  theme: theme,
                  isCircular: true,
                );
              },
              child: const Text('Open Cropper'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Cropper'));
    await tester.pumpAndSettle();

    expect(find.text('Crop Image'), findsOneWidget);
    expect(find.byKey(const ValueKey('clone_cropper_ratio_1:1')), findsOneWidget);
    expect(find.byKey(const ValueKey('clone_cropper_ratio_16:9')), findsOneWidget);
    expect(find.byKey(const ValueKey('clone_cropper_ratio_9:16')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('clone_cropper_ratio_16:9')));
    await tester.pumpAndSettle();
    final arWidget = tester.widget<AspectRatio>(find.byType(AspectRatio));
    expect(arWidget.aspectRatio, closeTo(16 / 9, 0.01));

    await tester.tap(find.byKey(const ValueKey('clone_cropper_apply_btn')));
    await tester.pumpAndSettle();
    expect(returnedPath, isNotNull);
  });
}
