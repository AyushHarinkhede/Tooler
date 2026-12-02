import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tooler/data/periodic_properties_data.dart';
import 'package:tooler/data/periodic_special_elements.dart';
import 'package:tooler/data/periodic_table_data.dart';
import 'package:tooler/data/reference_tables_data.dart';
import 'package:tooler/screens/table_screen.dart';
import 'package:tooler/theme/stationery_theme.dart';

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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/native_sound'),
      (_) async => null,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/native_sound'),
      null,
    );
  });

  test(
      'Periodic table dataset contains all 118 unique elements, details, & curated Special Elements',
      () {
    expect(kPeriodicElements.length, 118);
    expect(kPeriodicElementDetails.length, 118);

    final numbers = kPeriodicElements.map((e) => e.number).toSet();
    final symbols = kPeriodicElements.map((e) => e.symbol).toSet();
    expect(numbers.length, 118);
    expect(symbols.length, 118);

    for (final el in kPeriodicElements) {
      final shellSum = el.shells.fold<int>(0, (acc, v) => acc + v);
      expect(
        shellSum,
        el.number,
        reason: 'Shell sum mismatch on ${el.number} ${el.symbol}',
      );
      expect(['s', 'p', 'd', 'f'], contains(el.block));
      expect(kPeriodicElementDetails.containsKey(el.number), isTrue);
    }

    final mg = kPeriodicElements.firstWhere((e) => e.number == 12);
    expect(mg.symbol, 'Mg');
    expect(mg.shells, [2, 8, 2]);
    expect(mg.electronConfig, '[Ne] 3s²');
    expect(mg.block, 's');

    final ac = kPeriodicElements.firstWhere((e) => e.number == 89);
    expect(ac.symbol, 'Ac');
    expect(ac.shells, [2, 8, 18, 32, 18, 9, 2]);
    expect(ac.block, 'f');

    // Verify 7 core + 6 more curated Special Elements & alloys
    final core = kSpecialElementProfiles.where((e) => !e.isMoreExtra).toList();
    final extra = kSpecialElementProfiles.where((e) => e.isMoreExtra).toList();
    expect(core.map((e) => e.name), [
      'Mercury',
      'Gold',
      'Lithium',
      'Bismuth',
      'Tungsten',
      'Titanium',
      'Radium',
    ]);
    expect(extra.map((e) => e.name), [
      'Nitinol',
      'Terfenol-D',
      'Cobalt Alloy',
      'Niobium',
      'Osmium',
      'Sodium',
    ]);

    // Verify multiplication 1..100,000 & Roman 1..100,000
    final multMax = ReferenceTablesRepository.buildMultiplicationTable(100000);
    expect(multMax.last.product, 1000000);
    expect(ReferenceTablesRepository.toRomanNumeral(100000), 'C\u0304');
  });

  testWidgets(
      'TableScreen opens Periodic Table first with enriched Element Sheet & Special Elements Hover Popup, then Multiplication & Reference tabs',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: TableScreen(theme: darkTheme),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Default first tab is now Periodic Table (Multiply comes second)
    final periodicX = tester
        .getTopLeft(find.byKey(const ValueKey('table_tab_periodic')))
        .dx;
    final multiplyX = tester
        .getTopLeft(find.byKey(const ValueKey('table_tab_multiplication')))
        .dx;
    expect(periodicX, lessThan(multiplyX));

    expect(
      find.byKey(const ValueKey('table_pt_horizontal_scroll')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('table_pt_block_s')), findsOneWidget);
    expect(find.byKey(const ValueKey('table_pt_block_p')), findsOneWidget);
    expect(find.byKey(const ValueKey('table_pt_block_d')), findsOneWidget);
    expect(find.byKey(const ValueKey('table_pt_block_f')), findsOneWidget);
    expect(find.byKey(const ValueKey('table_pt_state_Liquid')), findsOneWidget);
    expect(find.text('Categories'), findsOneWidget);
    expect(find.text('Alkali metal'), findsOneWidget);

    // Block filter displays block summary banner
    await tester.tap(find.byKey(const ValueKey('table_pt_block_f')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('table_pt_block_banner')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('table_pt_block_all')));
    await tester.pumpAndSettle();

    // Search and open Magnesium (12 Mg) -> inspect richer Overview metrics + Bohr shells + Key Uses
    await tester.enterText(
      find.byKey(const ValueKey('table_pt_search')),
      'Magnesium',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('table_pt_search_hit_12')));
    await tester.pumpAndSettle();

    expect(find.text('Magnesium'), findsWidgets);
    expect(find.text('Electron shells'), findsOneWidget);
    expect(find.text('[Ne] 3s²'), findsOneWidget);
    expect(find.text('Electrons per shell: 2, 8, 2'), findsOneWidget);
    expect(find.text('s-block'), findsWidgets);
    expect(find.text('Melting Point'), findsOneWidget);
    expect(find.text('650 °C'), findsOneWidget);
    expect(find.text('Key Uses'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('table_pt_next_elem')));
    await tester.pumpAndSettle();
    expect(find.text('Aluminium'), findsOneWidget);
    await tester.tap(find.text('Back to the table'));
    await tester.pumpAndSettle();

    // Clear search bar before scrolling to Special Elements button at bottom
    await tester.enterText(find.byKey(const ValueKey('table_pt_search')), '');
    await tester.pumpAndSettle();

    // 2. Tap Special Elements button at bottom of Periodic Table -> opens dedicated hover sheet
    final specialBtn = find.byKey(const ValueKey('table_pt_special_elements_btn'));
    await tester.scrollUntilVisible(
      specialBtn,
      250,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('table_body_scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(specialBtn);
    await tester.pumpAndSettle();
    await tester.tap(specialBtn);
    await tester.pumpAndSettle();

    expect(find.text('BEST PROPERTY'), findsWidgets);
    expect(find.byType(SvgPicture), findsWidgets);
    expect(find.text('Mercury'), findsWidgets);
    expect(find.text('Liquid Form'), findsOneWidget);
    expect(find.text('Expansion'), findsOneWidget);
    expect(find.text('Gold'), findsWidgets);
    expect(find.text('Non Rust'), findsOneWidget);
    expect(find.text('Bad Conductor of Air and Water'), findsOneWidget);
    expect(find.text('Holds Electricity Ions'), findsOneWidget);

    // Scroll down in Special Elements hover sheet to Titanium, Radium & More button
    final moreBtn = find.byKey(const ValueKey('table_pt_special_more_btn'));
    await tester.scrollUntilVisible(
      moreBtn,
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('table_pt_special_sheet_scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(moreBtn);
    await tester.pumpAndSettle();

    expect(find.text('Bad Conductor of Electricity'), findsOneWidget);
    expect(find.text('High Tensile'), findsOneWidget);
    expect(find.text('Low Magnetic Permeability'), findsOneWidget);
    expect(find.text('Glow'), findsOneWidget);
    expect(find.text('Carry Radiation'), findsOneWidget);

    // Expand More -> reveals Nitinol, Terfenol-D, Cobalt Alloy, Niobium, Osmium, Sodium
    await tester.tap(moreBtn);
    await tester.pumpAndSettle();

    expect(find.text('EXTRA METALS & SMART ALLOYS'), findsOneWidget);
    final sodiumBohr = find.byKey(const ValueKey('table_pt_special_bohr_sodium'));
    await tester.scrollUntilVisible(
      sodiumBohr,
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('table_pt_special_sheet_scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(sodiumBohr);
    await tester.pumpAndSettle();

    expect(find.text('Nitinol'), findsWidgets);
    expect(find.text('Terfenol-D'), findsWidgets);
    expect(find.text('Cobalt Alloy'), findsWidgets);
    expect(find.text('Niobium'), findsWidgets);
    expect(find.text('Osmium'), findsWidgets);
    expect(find.text('Sodium'), findsWidgets);

    // Scroll back up to "Back to the table" and close Special Elements hover sheet
    final backBtn = find.text('Back to the table');
    await tester.ensureVisible(backBtn);
    await tester.pumpAndSettle();
    await tester.tap(backBtn);
    await tester.pumpAndSettle();

    // 3. Switch to Multiplication (2nd tab): input 100000 (1 Lakh) & quick suggestions work
    Future<void> scrollAndTapTab(String tabKey) async {
      final finder = find.byKey(ValueKey(tabKey));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await scrollAndTapTab('table_tab_multiplication');
    expect(find.byKey(const ValueKey('table_mult_list_card')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('table_mult_input')),
      '100000',
    );
    await tester.pumpAndSettle();
    expect(find.text('Table of 1,00,000'), findsOneWidget);
    expect(find.text('= 10,00,000'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('table_mult_suggest_17')));
    await tester.pumpAndSettle();
    expect(find.text('Table of 17'), findsOneWidget);
    expect(find.text('= 170'), findsOneWidget);

    // 4. Verify Roman, Binary, Greek, Even/Odd, Math, Physics, Biology tabs cleanly
    await scrollAndTapTab('table_tab_roman');
    expect(find.byKey(const ValueKey('table_ds_roman_symbols')), findsOneWidget);

    await scrollAndTapTab('table_tab_binary');
    expect(find.byKey(const ValueKey('table_ds_logic_gates')), findsOneWidget);

    await scrollAndTapTab('table_tab_greek');
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Omega'), findsOneWidget);

    await scrollAndTapTab('table_tab_even_odd');
    expect(
      find.byKey(const ValueKey('table_ds_even_odd_pairs')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('table_eo_range_49976')));
    await tester.pumpAndSettle();
    expect(find.text('1,00,000'), findsOneWidget);

    await scrollAndTapTab('table_tab_math');
    expect(find.byKey(const ValueKey('table_ds_math_trig')), findsOneWidget);

    await scrollAndTapTab('table_tab_physics');
    expect(
      find.byKey(const ValueKey('table_ds_physics_constants')),
      findsOneWidget,
    );

    await scrollAndTapTab('table_tab_biology');
    expect(
      find.byKey(const ValueKey('table_ds_bio_blood_groups')),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
