import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tooler/main.dart';
import 'package:tooler/screens/welcome_screen.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  testWidgets('Tooler app smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ToolerApp(initialThemeMode: StationeryThemeMode.classicDoodle));
    expect(find.byType(ToolerApp), findsOneWidget);
  });

  testWidgets('onboarding presents the updated welcome, customization and legal steps',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: WelcomeScreen(
          initialTheme: StationeryTheme(StationeryThemeMode.blueprintChalkboard),
          onOnboardingComplete: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('Welcome to'), findsOneWidget);
    expect(find.text('Your Complete School Stationery Toolkit'), findsNothing);

    await tester.tap(find.text('Get Started'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Permissions'), findsOneWidget);

    await tester.tap(find.text('Skip for Now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Customize'), findsOneWidget);
    expect(find.text('Customize Your Look'), findsNothing);
    expect(find.text('Theme Palette'), findsNothing);
    expect(find.text('Material You'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Privacy & Terms'), findsOneWidget);
    expect(find.text('1. Zero-Trust Promise & Privacy at a Glance'), findsOneWidget);
  });
}
