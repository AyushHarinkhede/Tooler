import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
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
      'Periodic table dataset contains all 118 unique elements with valid shell sums & blocks',
      () {
    expect(kPeriodicElements.length, 118);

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

    // Verify multiplication 1..100,000 & Roman 1..100,000
    final multMax = ReferenceTablesRepository.buildMultiplicationTable(100000);
    expect(multMax.last.product, 1000000);
    expect(ReferenceTablesRepository.toRomanNumeral(100000), 'C\u0304');
  });

  testWidgets(
      'TableScreen renders Multiplication (up to 1L), swipeable Periodic Table with s/p/d/f blocks & Bohr shells sheet, Roman, Binary, Greek, Even/Odd, Math, Physics & Biology tables',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: TableScreen(theme: darkTheme),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Default tab is Multiply -> input 100000 (1 Lakh) & quick suggestions work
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

    // 2. Switch to Periodic Table (2nd tab): horizontal chart + blocks + Categories + Element Detail with Bohr shells
    await tester.tap(find.byKey(const ValueKey('table_tab_periodic')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('table_pt_horizontal_scroll')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('table_pt_block_s')), findsOneWidget);
    expect(find.byKey(const ValueKey('table_pt_block_p')), findsOneWidget);
    expect(find.byKey(const ValueKey('table_pt_block_d')), findsOneWidget);
    expect(find.byKey(const ValueKey('table_pt_block_f')), findsOneWidget);
    expect(find.text('Categories'), findsOneWidget);
    expect(find.text('Alkali metal'), findsOneWidget);

    // Block filter displays block summary banner
    await tester.tap(find.byKey(const ValueKey('table_pt_block_f')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('table_pt_block_banner')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('table_pt_block_all')));
    await tester.pumpAndSettle();

    // Search and open Magnesium (12 Mg) -> inspect Electron Shells & Overview & step to Aluminium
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

    await tester.tap(find.byKey(const ValueKey('table_pt_next_elem')));
    await tester.pumpAndSettle();
    expect(find.text('Aluminium'), findsOneWidget);
    await tester.tap(find.text('Back to the table'));
    await tester.pumpAndSettle();

    // 3. Verify Roman, Binary, Greek, Even/Odd, Math, Physics, Biology tabs cleanly
    Future<void> scrollAndTapTab(String tabKey) async {
      final finder = find.byKey(ValueKey(tabKey));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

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
