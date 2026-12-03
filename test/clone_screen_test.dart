import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/models/clone_models.dart';
import 'package:tooler/screens/clone_screen.dart';
import 'package:tooler/services/clone_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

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
      createdAtMs: 1700000000000,
    );
    final restoredProfile = CloneProfile.fromJson(profile.toJson());
    expect(restoredProfile.name, 'Riya');
    expect(restoredProfile.phoneNumber, '+91 99887 76655');
    expect(restoredProfile.dpPath, '/data/dp.png');
    expect(restoredProfile.bgPath, '/data/bg.jpg');
    expect(restoredProfile.preferredUi, CloneCallUiStyle.samsung);

    const call = CloneScheduledCall(
      id: 'c1',
      profileId: 'p1',
      callerName: 'Riya',
      callerNumber: '+91 99887 76655',
      uiStyle: CloneCallUiStyle.apple,
      deliveryMode: CloneCallDeliveryMode.alwaysFullscreen,
      scheduledAtMs: 1700000060000,
    );
    final restoredCall = CloneScheduledCall.fromJson(call.toJson());
    expect(restoredCall.uiStyle, CloneCallUiStyle.apple);
    expect(restoredCall.deliveryMode, CloneCallDeliveryMode.alwaysFullscreen);
    expect(restoredCall.isPending, isTrue);

    const msg = CloneScheduledMessage(
      id: 'm1',
      profileId: 'p1',
      senderName: 'Riya',
      senderNumber: '+91 99887 76655',
      messageBody: 'Call me back!',
      uiStyle: CloneCallUiStyle.samsung,
      deliveryMode: CloneMessageDeliveryMode.popupTapFullscreen,
      scheduledAtMs: 1700000090000,
    );
    final restoredMsg = CloneScheduledMessage.fromJson(msg.toJson());
    expect(restoredMsg.messageBody, 'Call me back!');
    expect(restoredMsg.uiStyle, CloneCallUiStyle.samsung);
    expect(restoredMsg.deliveryMode, CloneMessageDeliveryMode.popupTapFullscreen);
    expect(restoredMsg.isPending, isTrue);
  });

  test('CloneService syncs native call ended and message replied updates cleanly', () async {
    final service = CloneService();
    const call = CloneScheduledCall(
      id: 'call_sync_1',
      profileId: 'p1',
      callerName: 'Mom',
      callerNumber: '+91 98100 11223',
      uiStyle: CloneCallUiStyle.google,
      scheduledAtMs: 1700000100000,
    );
    const msg = CloneScheduledMessage(
      id: 'msg_sync_1',
      profileId: 'p1',
      senderName: 'Mom',
      senderNumber: '+91 98100 11223',
      messageBody: 'Dinner ready?',
      scheduledAtMs: 1700000200000,
    );
    await service.saveAndSyncCalls([call]);
    await service.saveAndSyncMessages([msg]);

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
      'CloneScreen shows both bottom options (Fake Call Assign & Fake Message Assign), supports multiple Fake Users, and schedules calls & messages',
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

    // 1. Situational readiness banner + both bottom options are rendered
    expect(find.textContaining('Clone Situational Delivery'), findsOneWidget);
    final callAssignBtn = find.byKey(const ValueKey('clone_fake_call_assign_btn'));
    final msgAssignBtn = find.byKey(const ValueKey('clone_fake_message_assign_btn'));
    expect(callAssignBtn, findsOneWidget);
    expect(msgAssignBtn, findsOneWidget);
    expect(find.text('Fake Call Assign'), findsOneWidget);
    expect(find.text('Fake Message Assign'), findsOneWidget);

    // 2. Create two Fake Users (multiple user support)
    await tester.tap(find.text('Add User'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'e.g. Mom, Aarav, Boss'),
      'Aarav Sharma',
    );
    await tester.ensureVisible(find.text('Apple iOS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apple iOS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Fake User'));
    await tester.pumpAndSettle();

    expect(find.text('Aarav Sharma'), findsOneWidget);

    await tester.tap(find.text('Add User'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'e.g. Mom, Aarav, Boss'),
      'Priya Verma',
    );
    await tester.tap(find.text('Save Fake User'));
    await tester.pumpAndSettle();

    expect(find.text('Priya Verma'), findsOneWidget);
    expect(find.text('Aarav Sharma'), findsOneWidget);

    // 3. Open Fake Call Assign and schedule a Google Dialer Fake Call
    await tester.tap(callAssignBtn);
    await tester.pumpAndSettle();

    expect(find.text('Google Dialer'), findsOneWidget);
    expect(find.text('Apple iOS'), findsOneWidget);
    expect(find.text('Samsung One UI'), findsOneWidget);
    expect(find.text('Tooler App UI'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('clone_confirm_call_schedule_btn')));
    await tester.pumpAndSettle();

    expect(
      recordedCloneCalls.any((c) => c.method == 'syncCalls'),
      isTrue,
    );

    // 4. Open Fake Message Assign and trigger situational notification
    await tester.tap(msgAssignBtn);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Arrival Behavior (Same Situational Engine as Call)'),
      findsOneWidget,
    );
    expect(find.text('Smart Auto'), findsOneWidget);
    expect(find.text('Popup -> Full'), findsOneWidget);
    expect(find.text('Notif Only'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Type the message to show in notification...'),
      'Reached office, call me in 5 mins',
    );
    await tester.tap(find.byKey(const ValueKey('clone_confirm_msg_schedule_btn')));
    await tester.pumpAndSettle();

    expect(
      recordedCloneCalls.any((c) => c.method == 'syncMessages'),
      isTrue,
    );
    expect(find.text('Reached office, call me in 5 mins'), findsOneWidget);
  });
}
