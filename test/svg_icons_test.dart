import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tooler/widgets_3d/globe_3d_radio_widget.dart';
import 'package:tooler/widgets_3d/tooler_svg_icons.dart';

void main() {
  testWidgets('ToolerSvgIcon renders crisp SVG for every icon kind', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Wrap(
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
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(ToolerSvgIcon), findsNWidgets(ToolerSvgKind.values.length));
    expect(find.byType(SvgPicture), findsNWidgets(ToolerSvgKind.values.length));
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
}
