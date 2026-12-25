import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tooler/data/periodic_special_elements.dart';
import 'package:tooler/widgets_3d/globe_3d_radio_widget.dart';
import 'package:tooler/widgets_3d/tooler_svg_icons.dart';

void main() {
  testWidgets('ToolerSvgIcon and SpecialPropertySvgIcon render crisp SVG for every kind', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                Wrap(
                  children: ToolerSvgKind.values
                      .map(
                        (kind) => ToolerSvgIcon(
                          kind: kind,
                          size: 18,
                          color: Colors.indigo,
                        ),
                      )
                      .toList(),
                ),
                Wrap(
                  children: SpecialPropertySvgKind.values
                      .map(
                        (kind) => SpecialPropertySvgIcon(
                          kind: kind,
                          size: 18,
                          color: Colors.amber,
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(ToolerSvgIcon), findsNWidgets(ToolerSvgKind.values.length));
    expect(
      find.byType(SpecialPropertySvgIcon),
      findsNWidgets(SpecialPropertySvgKind.values.length),
    );
    expect(
      find.byType(SvgPicture),
      findsNWidgets(ToolerSvgKind.values.length + SpecialPropertySvgKind.values.length),
    );
  });

  test('Special element profiles contain no Unicode emojis', () {
    final surrogateOrDingbat = RegExp(r'[\uD800-\uDBFF][\uDC00-\uDFFF]|[\u2600-\u27BF]');
    for (final profile in kSpecialElementProfiles) {
      expect(surrogateOrDingbat.hasMatch(profile.name), isFalse);
      expect(surrogateOrDingbat.hasMatch(profile.bestPropertyTitle), isFalse);
      expect(surrogateOrDingbat.hasMatch(profile.bestPropertyDetail), isFalse);
      for (final prop in profile.properties) {
        expect(surrogateOrDingbat.hasMatch(prop.label), isFalse);
      }
    }
  });

  testWidgets('CountryFlagSvg renders SVG flags for all radio hubs and sizer standards', (tester) async {
    final codes = <String>{
      ...kGlobalRadioHubs.map((h) => h.code),
      'US',
      'IN',
      'GB',
      'EU',
      'ZZ',
    }.toList();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Wrap(
              children: codes
                  .map(
                    (code) => CountryFlagSvg(
                      code: code,
                      width: 18,
                      height: 12,
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(CountryFlagSvg), findsNWidgets(codes.length));
    expect(find.byType(SvgPicture), findsNWidgets(codes.length));
  });

  test('Global radio hubs contain no Unicode flag or surrogate-pair emojis', () {
    final surrogateOrDingbat = RegExp(r'[\uD800-\uDBFF][\uDC00-\uDFFF]|[\u2600-\u27BF]');
    for (final hub in kGlobalRadioHubs) {
      expect(
        surrogateOrDingbat.hasMatch(hub.flag),
        isFalse,
        reason: 'Unexpected emoji in hub.flag for ${hub.code}: ${hub.flag}',
      );
      expect(hub.flag, isNotEmpty);
    }
  });

  test('SettingsStatusSvgIcon colors only the 3 toggle knobs based on update/online status', () {
    const track = Color(0xFFF5F5F5);

    final unknownColor = SettingsStatusSvgIcon.resolveKnobColor(
      fallbackColor: track,
      isDark: true,
      isOnline: null,
      hasUpdate: false,
    );
    expect(unknownColor, equals(track));

    final onlineColor = SettingsStatusSvgIcon.resolveKnobColor(
      fallbackColor: track,
      isDark: true,
      isOnline: true,
      hasUpdate: false,
    );
    expect(onlineColor, equals(const Color(0xFF22C55E)));

    final offlineColor = SettingsStatusSvgIcon.resolveKnobColor(
      fallbackColor: track,
      isDark: true,
      isOnline: false,
      hasUpdate: false,
    );
    expect(offlineColor, equals(const Color(0xFFEF4444)));

    // Update available takes priority over online and offline states
    final updateOverOnline = SettingsStatusSvgIcon.resolveKnobColor(
      fallbackColor: track,
      isDark: true,
      isOnline: true,
      hasUpdate: true,
    );
    final updateOverOffline = SettingsStatusSvgIcon.resolveKnobColor(
      fallbackColor: track,
      isDark: true,
      isOnline: false,
      hasUpdate: true,
    );
    expect(updateOverOnline, equals(const Color(0xFF3B82F6)));
    expect(updateOverOffline, equals(const Color(0xFF3B82F6)));

    final svg = SettingsStatusSvgIcon.buildSvg(
      lineColor: track,
      knobColor: onlineColor,
    );
    // All 6 track segments (3 split slider lines) remain in lineColor (#f5f5f5)
    expect(RegExp(r'<line\b[^>]*stroke="#f5f5f5"').allMatches(svg).length, equals(6));
    // All 3 toggle bar buttons use knobColor (#22c55e)
    expect(RegExp(r'<circle\b[^>]*fill="#22c55e"').allMatches(svg).length, equals(3));
    expect(RegExp(r'<line\b[^>]*stroke="#22c55e"').allMatches(svg).length, equals(0));
  });

  testWidgets('SettingsStatusSvgIcon renders SVG across unknown, online, offline, and update states', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              SettingsStatusSvgIcon(lineColor: Colors.white, isDark: true),
              SettingsStatusSvgIcon(lineColor: Colors.white, isDark: true, isOnline: true),
              SettingsStatusSvgIcon(lineColor: Colors.white, isDark: true, isOnline: false),
              SettingsStatusSvgIcon(lineColor: Colors.white, isDark: true, isOnline: true, hasUpdate: true),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(SettingsStatusSvgIcon), findsNWidgets(4));
    expect(find.byType(SvgPicture), findsNWidgets(4));
    expect(find.bySemanticsLabel('Settings'), findsOneWidget);
    expect(find.bySemanticsLabel('Settings, online'), findsOneWidget);
    expect(find.bySemanticsLabel('Settings, offline'), findsOneWidget);
    expect(find.bySemanticsLabel('Settings, update available'), findsOneWidget);
  });
}
