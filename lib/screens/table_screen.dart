import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../data/periodic_table_data.dart';
import '../data/reference_tables_data.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';

enum _TableCategoryTab {
  multiplication,
  periodic,
  roman,
  binary,
  greek,
  evenOdd,
  math,
  physics,
  biology,
}

extension _TableCategoryTabX on _TableCategoryTab {
  String get keyName {
    switch (this) {
      case _TableCategoryTab.multiplication:
        return 'multiplication';
      case _TableCategoryTab.periodic:
        return 'periodic';
      case _TableCategoryTab.roman:
        return 'roman';
      case _TableCategoryTab.binary:
        return 'binary';
      case _TableCategoryTab.greek:
        return 'greek';
      case _TableCategoryTab.evenOdd:
        return 'even_odd';
      case _TableCategoryTab.math:
        return 'math';
      case _TableCategoryTab.physics:
        return 'physics';
      case _TableCategoryTab.biology:
        return 'biology';
    }
  }

  String get title {
    switch (this) {
      case _TableCategoryTab.multiplication:
        return 'Multiply';
      case _TableCategoryTab.periodic:
        return 'Periodic';
      case _TableCategoryTab.roman:
        return 'Roman';
      case _TableCategoryTab.binary:
        return 'Binary';
      case _TableCategoryTab.greek:
        return 'Greek αβγδ';
      case _TableCategoryTab.evenOdd:
        return 'Even & Odd';
      case _TableCategoryTab.math:
        return 'Math';
      case _TableCategoryTab.physics:
        return 'Physics';
      case _TableCategoryTab.biology:
        return 'Biology';
    }
  }

  IconData get icon {
    switch (this) {
      case _TableCategoryTab.multiplication:
        return Icons.close_rounded;
      case _TableCategoryTab.periodic:
        return Icons.science_rounded;
      case _TableCategoryTab.roman:
        return Icons.account_balance_rounded;
      case _TableCategoryTab.binary:
        return Icons.memory_rounded;
      case _TableCategoryTab.greek:
        return Icons.functions_rounded;
      case _TableCategoryTab.evenOdd:
        return Icons.filter_2_rounded;
      case _TableCategoryTab.math:
        return Icons.calculate_rounded;
      case _TableCategoryTab.physics:
        return Icons.bolt_rounded;
      case _TableCategoryTab.biology:
        return Icons.biotech_rounded;
    }
  }
}

/// ---------------------------------------------------------------------------
/// TOOLER TABLES ATLAS SCREEN
/// - Multiplication Tables (1 to 1,00,000) with numeric entry & suggestions
/// - Side-by-side scrollable Periodic Table (all 118 elements, s/p/d/f blocks,
///   categories filter, search, & Bohr Electron Shells visualizer hover view)
/// - Roman, Binary, Greek Alphabet (Alpha..Omega), Even & Odd, Math, Physics,
///   and Biology reference tables styled seamlessly with StationeryTheme.
/// ---------------------------------------------------------------------------
class TableScreen extends StatefulWidget {
  final StationeryTheme theme;

  const TableScreen({super.key, required this.theme});

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends State<TableScreen> {
  _TableCategoryTab _activeTab = _TableCategoryTab.multiplication;

  // Multiplication state (1 .. 100,000)
  final TextEditingController _multController = TextEditingController(text: '12');
  int _multBase = 12;
  int _multDepth = 10;
  String? _multValidationNote;

  // Periodic table filters
  final TextEditingController _ptSearchController = TextEditingController();
  String _ptQuery = '';
  String _selectedBlock = 'all'; // 'all', 's', 'p', 'd', 'f'
  ElementCategory? _selectedCategory;

  // Even/Odd starting pair index (1 .. 50,000 => up to 1,00,000)
  int _evenOddStartPair = 1;

  // Optional search query for Reference tables (Math, Physics, Biology, Greek...)
  final TextEditingController _refFilterController = TextEditingController();
  String _refFilterQuery = '';

  late final Map<(int row, int col), PeriodicElement> _gridLookup;
  late final Map<int, PeriodicElement> _byAtomicNumber;

  @override
  void initState() {
    super.initState();
    _gridLookup = {
      for (final e in kPeriodicElements) (e.gridRow, e.gridCol): e,
    };
    _byAtomicNumber = {
      for (final e in kPeriodicElements) e.number: e,
    };
    _ptSearchController.addListener(() {
      setState(() => _ptQuery = _ptSearchController.text.trim().toLowerCase());
    });
    _refFilterController.addListener(() {
      setState(
        () => _refFilterQuery = _refFilterController.text.trim().toLowerCase(),
      );
    });
  }

  @override
  void dispose() {
    _multController.dispose();
    _ptSearchController.dispose();
    _refFilterController.dispose();
    super.dispose();
  }

  void _setMultiplicationBase(int value, {bool syncText = true}) {
    if (value < 1 || value > ReferenceTablesRepository.maxMultiplicationBase) {
      setState(() {
        _multValidationNote = 'Enter a whole number between 1 and 1,00,000';
      });
      return;
    }
    setState(() {
      _multBase = value;
      _multValidationNote = null;
      if (syncText) {
        _multController.text = '$value';
        _multController.selection = TextSelection.collapsed(
          offset: _multController.text.length,
        );
      }
    });
  }

  void _onMultiplicationInputChanged(String raw) {
    final trimmed = raw.replaceAll(',', '').trim();
    if (trimmed.isEmpty) {
      setState(() => _multValidationNote = 'Type any number from 1 to 1,00,000');
      return;
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null) {
      setState(() => _multValidationNote = 'Digits only (1 to 1,00,000)');
      return;
    }
    if (parsed < 1 || parsed > ReferenceTablesRepository.maxMultiplicationBase) {
      setState(() => _multValidationNote = 'Supported range is 1 to 1,00,000');
      return;
    }
    _setMultiplicationBase(parsed, syncText: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Horizontal Table Category Selector Bar
            Container(
              height: 52,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: theme.bg,
                border: Border(
                  bottom: BorderSide(color: theme.border, width: 1),
                ),
              ),
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                scrollDirection: Axis.horizontal,
                itemCount: _TableCategoryTab.values.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final tab = _TableCategoryTab.values[idx];
                  final active = _activeTab == tab;
                  return BouncyTap(
                    key: ValueKey('table_tab_${tab.keyName}'),
                    onTap: () {
                      SoundService().playTap();
                      setState(() {
                        _activeTab = tab;
                        _refFilterController.clear();
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: active ? theme.primary : theme.cardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: active ? theme.primary : theme.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            tab.icon,
                            size: 15,
                            color: active ? Colors.white : theme.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            tab.title,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: active ? Colors.white : theme.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

            // Active Table Body
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                child: _buildActiveTabBody(theme),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveTabBody(StationeryTheme theme) {
    switch (_activeTab) {
      case _TableCategoryTab.multiplication:
        return _buildMultiplicationView(theme);
      case _TableCategoryTab.periodic:
        return _buildPeriodicTableView(theme);
      case _TableCategoryTab.roman:
        return _buildReferenceCategoryView(
          theme,
          headline: 'Roman Numerals Reference',
          subtitle: 'Base rules, standard 1–1,000 and Vinculum up to 1,00,000',
          datasets: ReferenceTablesRepository.buildRomanTables(),
        );
      case _TableCategoryTab.binary:
        return _buildReferenceCategoryView(
          theme,
          headline: 'Binary & Digital Logic Tables',
          subtitle: 'Base-2 counting, powers of 2 & Boolean truth tables',
          datasets: ReferenceTablesRepository.buildBinaryTables(),
        );
      case _TableCategoryTab.greek:
        return _buildReferenceCategoryView(
          theme,
          headline: 'Greek Alphabet (Α α – Ω ω)',
          subtitle: 'Alpha, Beta, Gamma, Delta to Omega with science uses',
          datasets: ReferenceTablesRepository.greekTables,
        );
      case _TableCategoryTab.evenOdd:
        return _buildEvenOddView(theme);
      case _TableCategoryTab.math:
        return _buildReferenceCategoryView(
          theme,
          headline: 'Mathematics Tables',
          subtitle: 'Squares, cubes, trig exact angles, primes & SI prefixes',
          datasets: ReferenceTablesRepository.buildMathTables(),
        );
      case _TableCategoryTab.physics:
        return _buildReferenceCategoryView(
          theme,
          headline: 'Physics Constants & Units',
          subtitle: 'Fundamental CODATA constants, SI units & EM spectrum',
          datasets: ReferenceTablesRepository.physicsTables,
        );
      case _TableCategoryTab.biology:
        return _buildReferenceCategoryView(
          theme,
          headline: 'Biology & Physiology Tables',
          subtitle: 'Blood groups (ABO/Rh), vitamins, DNA codons & vitals',
          datasets: ReferenceTablesRepository.biologyTables,
        );
    }
  }

  // ===========================================================================
  // 1. MULTIPLICATION TABLE (1 TO 1,00,000)
  // ===========================================================================

  Widget _buildMultiplicationView(StationeryTheme theme) {
    final rows = ReferenceTablesRepository.buildMultiplicationTable(
      _multBase,
      maxMultiplier: _multDepth,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Material Input & Suggestion Card
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: theme.border, width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: theme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.close_rounded,
                      color: theme.primary,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Multiplication Table (1 – 1,00,000)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                        Text(
                          'Enter any number up to 1 Lakh or pick a quick suggestion',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  BouncyTap(
                    key: const ValueKey('table_mult_minus'),
                    onTap: () {
                      SoundService().playTap();
                      if (_multBase > 1) _setMultiplicationBase(_multBase - 1);
                    },
                    child: Container(
                      width: 42,
                      height: 46,
                      decoration: BoxDecoration(
                        color: theme.lavenderCard,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: theme.border),
                      ),
                      child: Icon(Icons.remove_rounded, color: theme.text),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('table_mult_input'),
                      controller: _multController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                      textAlign: TextAlign.center,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                      decoration: InputDecoration(
                        hintText: '1 – 100000',
                        hintStyle: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          color: theme.textSecondary,
                        ),
                        filled: true,
                        fillColor: theme.bg,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: theme.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: theme.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: theme.primary, width: 1.6),
                        ),
                      ),
                      onChanged: _onMultiplicationInputChanged,
                    ),
                  ),
                  const SizedBox(width: 8),
                  BouncyTap(
                    key: const ValueKey('table_mult_plus'),
                    onTap: () {
                      SoundService().playTap();
                      if (_multBase <
                          ReferenceTablesRepository.maxMultiplicationBase) {
                        _setMultiplicationBase(_multBase + 1);
                      }
                    },
                    child: Container(
                      width: 42,
                      height: 46,
                      decoration: BoxDecoration(
                        color: theme.lavenderCard,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: theme.border),
                      ),
                      child: Icon(Icons.add_rounded, color: theme.text),
                    ),
                  ),
                ],
              ),
              if (_multValidationNote != null) ...[
                const SizedBox(height: 6),
                Text(
                  _multValidationNote!,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFEF4444),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Quick Suggestions',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount:
                      ReferenceTablesRepository.multiplicationSuggestions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, idx) {
                    final n =
                        ReferenceTablesRepository.multiplicationSuggestions[idx];
                    final selected = _multBase == n;
                    return BouncyTap(
                      key: ValueKey('table_mult_suggest_$n'),
                      onTap: () {
                        SoundService().playTap();
                        _setMultiplicationBase(n);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: selected ? theme.primary : theme.lavenderCard,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected ? theme.primary : theme.border,
                          ),
                        ),
                        child: Text(
                          ReferenceTablesRepository.formatIndian(n),
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: selected ? Colors.white : theme.text,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Rows:',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: theme.textSecondary,
                    ),
                  ),
                  ...[10, 12, 20].map((d) {
                    final sel = _multDepth == d;
                    return ChoiceChip(
                      key: ValueKey('table_mult_depth_$d'),
                      label: Text('× $d'),
                      selected: sel,
                      selectedColor: theme.primary.withValues(alpha: 0.2),
                      labelStyle: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: sel ? theme.primary : theme.text,
                      ),
                      onSelected: (_) {
                        SoundService().playTap();
                        setState(() => _multDepth = d);
                      },
                    );
                  }),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Material List Table Output Card
        Container(
          key: const ValueKey('table_mult_list_card'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: theme.border, width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Table of ${ReferenceTablesRepository.formatIndian(_multBase)}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy table',
                    onPressed: () {
                      final text = rows
                          .map((r) => '${r.base} × ${r.multiplier} = ${r.product}')
                          .join('\n');
                      Clipboard.setData(ClipboardData(text: text));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Copied table of $_multBase'),
                          duration: const Duration(seconds: 1),
                        ),
                      );
                    },
                    icon: Icon(Icons.copy_rounded, size: 18, color: theme.primary),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ...rows.map((r) {
                final isEvenRow = r.multiplier.isEven;
                return Container(
                  key: ValueKey('table_mult_row_${r.multiplier}'),
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isEvenRow ? theme.bg : theme.lavenderCard,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        decoration: BoxDecoration(
                          color: theme.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '×${r.multiplier}',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: theme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${ReferenceTablesRepository.formatIndian(r.base)} × ${r.multiplier}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: theme.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '= ${ReferenceTablesRepository.formatIndian(r.product)}',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: theme.primary,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // 2. INTERACTIVE PERIODIC TABLE (SIDE-BY-SIDE SWIPE + s/p/d/f BLOCKS + BOHR SHELLS)
  // ===========================================================================

  bool _matchesPeriodicFilters(PeriodicElement e) {
    if (_selectedBlock != 'all' && e.block != _selectedBlock) {
      return false;
    }
    if (_selectedCategory != null && e.category != _selectedCategory) {
      return false;
    }
    if (_ptQuery.isNotEmpty) {
      final hit = e.name.toLowerCase().contains(_ptQuery) ||
          e.symbol.toLowerCase() == _ptQuery ||
          e.symbol.toLowerCase().contains(_ptQuery) ||
          '${e.number}' == _ptQuery;
      if (!hit) return false;
    }
    return true;
  }

  bool get _hasActivePeriodicFilter =>
      _selectedBlock != 'all' ||
      _selectedCategory != null ||
      _ptQuery.isNotEmpty;

  Widget _buildPeriodicTableView(StationeryTheme theme) {
    final searchMatches = _ptQuery.isEmpty
        ? const <PeriodicElement>[]
        : kPeriodicElements
            .where(_matchesPeriodicFilters)
            .take(8)
            .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Search Bar matching screenshot ("Search by name, symbol or number")
        TextField(
          key: const ValueKey('table_pt_search'),
          controller: _ptSearchController,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: theme.text,
          ),
          decoration: InputDecoration(
            hintText: 'Search by name, symbol or number',
            hintStyle: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              color: theme.textSecondary,
            ),
            prefixIcon: Icon(Icons.search_rounded, color: theme.primary),
            suffixIcon: _ptQuery.isNotEmpty
                ? IconButton(
                    icon: Icon(Icons.clear_rounded, color: theme.textSecondary),
                    onPressed: _ptSearchController.clear,
                  )
                : null,
            filled: true,
            fillColor: theme.cardBg,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 11,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: theme.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: theme.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: theme.primary, width: 1.5),
            ),
          ),
        ),

        if (searchMatches.isNotEmpty) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: searchMatches.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final el = searchMatches[idx];
                return BouncyTap(
                  key: ValueKey('table_pt_search_hit_${el.number}'),
                  onTap: () => _openElementDetailSheet(el),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: el.category.tileColor(isDark: theme.isDark),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.border),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${el.number} ${el.symbol} • ${el.name}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],

        const SizedBox(height: 10),

        // 2. s / p / d / f Block Filter Pills
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final b in [
              ('all', 'All Blocks'),
              ('s', 's-block'),
              ('p', 'p-block'),
              ('d', 'd-block'),
              ('f', 'f-block'),
            ])
              BouncyTap(
                key: ValueKey('table_pt_block_${b.$1}'),
                onTap: () {
                  SoundService().playTap();
                  setState(() => _selectedBlock = b.$1);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: _selectedBlock == b.$1
                        ? theme.primary
                        : theme.cardBg,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: _selectedBlock == b.$1
                          ? theme.primary
                          : theme.border,
                    ),
                  ),
                  child: Text(
                    b.$2,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: _selectedBlock == b.$1
                          ? Colors.white
                          : theme.text,
                    ),
                  ),
                ),
              ),
          ],
        ),

        if (_selectedBlock != 'all') ...[
          const SizedBox(height: 8),
          Container(
            key: const ValueKey('table_pt_block_banner'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: theme.lavenderCard,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.border),
            ),
            child: Text(
              _blockDescription(_selectedBlock),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: theme.text,
              ),
            ),
          ),
        ],

        const SizedBox(height: 12),

        // 3. SIDE-TO-SIDE HORIZONTALLY SCROLLABLE 18-COLUMN PERIODIC CHART
        Container(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 14),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: theme.border, width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.swipe_rounded, size: 15, color: theme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Swipe sideways across Groups 1–18 • Tap any element',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                key: const ValueKey('table_pt_horizontal_scroll'),
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Group Headers 1..18
                    Row(
                      children: [
                        for (int col = 1; col <= 18; col++)
                          SizedBox(
                            width: 52,
                            child: Text(
                              '$col',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: theme.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    // Main Period Rows 1..7
                    for (int row = 1; row <= 7; row++)
                      Row(
                        children: [
                          for (int col = 1; col <= 18; col++)
                            _buildGridCell(theme, row, col),
                        ],
                      ),
                    const SizedBox(height: 12),
                    // Inner Transition f-block Rows (57-71 Lanthanides & 89-103 Actinides)
                    for (int row = 8; row <= 9; row++)
                      Row(
                        children: [
                          for (int col = 1; col <= 18; col++)
                            _buildGridCell(theme, row, col),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 4. Categories Legend & Filter Pills (matches screenshots 1, 3, 5)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: theme.border, width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Categories',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                  ),
                  if (_selectedCategory != null ||
                      _selectedBlock != 'all' ||
                      _ptQuery.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _selectedCategory = null;
                          _selectedBlock = 'all';
                          _ptSearchController.clear();
                        });
                      },
                      child: const Text('Reset Filter'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: ElementCategory.values.map((cat) {
                  final active = _selectedCategory == cat;
                  return BouncyTap(
                    key: ValueKey('table_pt_cat_${cat.name}'),
                    onTap: () {
                      SoundService().playTap();
                      setState(() {
                        _selectedCategory = active ? null : cat;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? cat.tileColor(isDark: theme.isDark)
                            : theme.bg,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: active ? cat.accentDotColor() : theme.border,
                          width: active ? 1.4 : 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: cat.accentDotColor(),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            cat.label,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight:
                                  active ? FontWeight.w800 : FontWeight.w600,
                              color: theme.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _blockDescription(String block) {
    switch (block) {
      case 's':
        return 's-block • Groups 1–2 + He • Alkali & Alkaline Earth Metals (ns¹–²)';
      case 'p':
        return 'p-block • Groups 13–18 (except He) • Nonmetals, Metalloids, Halogens, Noble Gases';
      case 'd':
        return 'd-block • Groups 3–12 • Transition Metals filling d subshell';
      case 'f':
        return 'f-block • Lanthanides (57–71) & Actinides (89–103) • Inner Transition Series';
      default:
        return '';
    }
  }

  Widget _buildGridCell(StationeryTheme theme, int row, int col) {
    // Special Lanthanide / Actinide series placeholders in Group 3 rows 6 & 7
    if (col == 3 && (row == 6 || row == 7)) {
      final isLan = row == 6;
      final cat =
          isLan ? ElementCategory.lanthanide : ElementCategory.actinide;
      final matchesFilter = !_hasActivePeriodicFilter ||
          (_selectedBlock == 'all' || _selectedBlock == 'f') &&
              (_selectedCategory == null || _selectedCategory == cat);

      return Opacity(
        opacity: matchesFilter ? 1.0 : 0.25,
        child: GestureDetector(
          onTap: () {
            SoundService().playTap();
            setState(() => _selectedCategory = cat);
          },
          child: Container(
            width: 48,
            height: 52,
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: cat.tileColor(isDark: theme.isDark),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: cat.accentDotColor().withValues(alpha: 0.45),
              ),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  isLan ? '57–71' : '89–103',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
                Text(
                  'f',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final el = _gridLookup[(row, col)];
    if (el == null) {
      return const SizedBox(width: 52, height: 56);
    }

    final matches = !_hasActivePeriodicFilter || _matchesPeriodicFilters(el);

    return Opacity(
      opacity: matches ? 1.0 : 0.22,
      child: GestureDetector(
        key: ValueKey('pt_elem_${el.number}'),
        onTap: () => _openElementDetailSheet(el),
        child: Container(
          width: 48,
          height: 52,
          margin: const EdgeInsets.all(2),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          decoration: BoxDecoration(
            color: el.category.tileColor(isDark: theme.isDark),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: matches && _hasActivePeriodicFilter
                  ? el.category.accentDotColor()
                  : el.category.accentDotColor().withValues(alpha: 0.35),
              width: matches && _hasActivePeriodicFilter ? 1.4 : 1.0,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: Text(
                      '${el.number}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: theme.text.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 2),
                    child: Text(
                      el.block,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 7.5,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                el.symbol,
                maxLines: 1,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: theme.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openElementDetailSheet(PeriodicElement initial) async {
    SoundService().playClick();
    final theme = widget.theme;
    var current = initial;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final prevEl =
                current.number > 1 ? _byAtomicNumber[current.number - 1] : null;
            final nextEl = current.number < 118
                ? _byAtomicNumber[current.number + 1]
                : null;
            final tileColor = current.category.tileColor(isDark: theme.isDark);
            final accentColor = current.category.accentDotColor();

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(modalCtx).size.height * 0.86,
                ),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: theme.border,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            size: 16,
                            color: theme.primary,
                          ),
                          label: Text(
                            'Back to the table',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: theme.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      // Header: Colored Square Element Badge + Name + Mass
                      Row(
                        children: [
                          Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              color: tileColor,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: accentColor, width: 1.5),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${current.number}',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: theme.text,
                                  ),
                                ),
                                Text(
                                  current.symbol,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 25,
                                    fontWeight: FontWeight.w900,
                                    color: theme.text,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  current.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w900,
                                    color: theme.text,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${current.category.label} • ${current.block}-block',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  current.atomicMass,
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: accentColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 14),

                      // Prev / Next Element Navigation Pills matching Screenshots 2 & 4
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              key: const ValueKey('table_pt_prev_elem'),
                              onPressed: prevEl == null
                                  ? null
                                  : () => setModalState(() => current = prevEl),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 11,
                                ),
                                side: BorderSide(color: theme.border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(24),
                                ),
                              ),
                              child: Text(
                                prevEl != null
                                    ? '< ${prevEl.number} ${prevEl.name}'
                                    : 'First Element',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: prevEl != null
                                      ? theme.text
                                      : theme.textSecondary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(
                              key: const ValueKey('table_pt_next_elem'),
                              onPressed: nextEl == null
                                  ? null
                                  : () => setModalState(() => current = nextEl),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 11,
                                ),
                                side: BorderSide(color: theme.border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(24),
                                ),
                              ),
                              child: Text(
                                nextEl != null
                                    ? '${nextEl.number} ${nextEl.name} >'
                                    : 'Last Element',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: nextEl != null
                                      ? theme.text
                                      : theme.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 14),

                      // Electron Shells Visualizer Card matching Screenshots 2 & 4
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: theme.border, width: 1.2),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Electron shells',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 220,
                              child: CustomPaint(
                                painter: _ElectronShellPainter(
                                  symbol: current.symbol,
                                  shells: current.shells,
                                  nucleusColor: tileColor,
                                  ringColor: theme.border,
                                  dotColor: accentColor,
                                  symbolColor: theme.text,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              current.electronConfig,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Electrons per shell: ${current.shells.join(', ')}',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),

                      // Overview Details Card matching Screenshots 2 & 4
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: theme.border, width: 1.2),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Overview',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _OverviewPropRow(
                              theme: theme,
                              label: 'Atomic number',
                              value: '${current.number}',
                            ),
                            _OverviewPropRow(
                              theme: theme,
                              label: 'Symbol',
                              value: current.symbol,
                            ),
                            _OverviewPropRow(
                              theme: theme,
                              label: 'Atomic mass',
                              value: current.atomicMass,
                            ),
                            _OverviewPropRow(
                              theme: theme,
                              label: 'Category',
                              value: current.category.label,
                            ),
                            _OverviewPropRow(
                              theme: theme,
                              label: 'Block',
                              value: '${current.block}-block',
                            ),
                            _OverviewPropRow(
                              theme: theme,
                              label: 'Group / Period',
                              value:
                                  'Group ${current.group} • Period ${current.period}',
                            ),
                            _OverviewPropRow(
                              theme: theme,
                              label: 'Standard State',
                              value: current.state,
                              isLast: true,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ===========================================================================
  // 3. EVEN & ODD INTERACTIVE RANGE VIEW
  // ===========================================================================

  Widget _buildEvenOddView(StationeryTheme theme) {
    final datasets = ReferenceTablesRepository.buildEvenOddTables(
      startPairIndex: _evenOddStartPair,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.border, width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Even & Odd Sequence Explorer (up to 1,00,000)',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  (1, '1 – 50'),
                  (26, '51 – 100'),
                  (251, '501 – 550'),
                  (501, '1,001 – 1,050'),
                  (49976, '99,951 – 1,00,000'),
                ].map((opt) {
                  final sel = _evenOddStartPair == opt.$1;
                  return ChoiceChip(
                    key: ValueKey('table_eo_range_${opt.$1}'),
                    label: Text(opt.$2),
                    selected: sel,
                    selectedColor: theme.primary.withValues(alpha: 0.2),
                    labelStyle: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: sel ? theme.primary : theme.text,
                    ),
                    onSelected: (_) {
                      SoundService().playTap();
                      setState(() => _evenOddStartPair = opt.$1);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final ds in datasets) ...[
          _ReferenceDatasetCard(
            theme: theme,
            dataset: ds,
            filterQuery: '',
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  // ===========================================================================
  // 4. GENERIC REFERENCE TABLES (ROMAN, BINARY, GREEK, MATH, PHYSICS, BIOLOGY)
  // ===========================================================================

  Widget _buildReferenceCategoryView(
    StationeryTheme theme, {
    required String headline,
    required String subtitle,
    required List<ReferenceTableDataset> datasets,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.lavenderCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                headline,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('table_ref_filter'),
                controller: _refFilterController,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: theme.text,
                ),
                decoration: InputDecoration(
                  hintText: 'Filter rows...',
                  hintStyle: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: theme.textSecondary,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: theme.primary,
                  ),
                  suffixIcon: _refFilterQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 17),
                          onPressed: _refFilterController.clear,
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: theme.cardBg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: theme.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: theme.border),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final ds in datasets) ...[
          _ReferenceDatasetCard(
            theme: theme,
            dataset: ds,
            filterQuery: _refFilterQuery,
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _ReferenceDatasetCard extends StatelessWidget {
  final StationeryTheme theme;
  final ReferenceTableDataset dataset;
  final String filterQuery;

  const _ReferenceDatasetCard({
    required this.theme,
    required this.dataset,
    required this.filterQuery,
  });

  @override
  Widget build(BuildContext context) {
    final visibleRows = filterQuery.isEmpty
        ? dataset.rows
        : dataset.rows
            .where(
              (r) => r.cells.any((c) => c.toLowerCase().contains(filterQuery)),
            )
            .toList();

    if (filterQuery.isNotEmpty && visibleRows.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      key: ValueKey('table_ds_${dataset.id}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            dataset.title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            dataset.subtitle,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          // Header Row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: theme.primary.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                for (int i = 0; i < dataset.columns.length; i++)
                  Expanded(
                    flex: i == dataset.columns.length - 1 ? 3 : 2,
                    child: Padding(
                      padding: EdgeInsets.only(right: i < dataset.columns.length - 1 ? 6 : 0),
                      child: Text(
                        dataset.columns[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: theme.primary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          ...List.generate(visibleRows.length, (idx) {
            final row = visibleRows[idx];
            return Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: idx.isEven ? theme.bg : theme.lavenderCard,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.border.withValues(alpha: 0.65)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (int i = 0; i < row.cells.length; i++)
                    Expanded(
                      flex: i == row.cells.length - 1 ? 3 : 2,
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: i < row.cells.length - 1 ? 6 : 0,
                        ),
                        child: Text(
                          row.cells[i],
                          style: i == 0
                              ? GoogleFonts.jetBrainsMono(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: theme.text,
                                )
                              : GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  fontWeight: i == 1 && row.cells.length == 2
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: theme.text,
                                ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _OverviewPropRow extends StatelessWidget {
  final StationeryTheme theme;
  final String label;
  final String value;
  final bool isLast;

  const _OverviewPropRow({
    required this.theme,
    required this.label,
    required this.value,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: theme.text,
          ),
        ),
        if (!isLast) ...[
          const SizedBox(height: 8),
          Divider(color: theme.border.withValues(alpha: 0.7), height: 1),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

/// Custom Painter for Bohr Electron Shell Rings & Electron Dots matching the
/// Periodic Table screenshots.
class _ElectronShellPainter extends CustomPainter {
  final String symbol;
  final List<int> shells;
  final Color nucleusColor;
  final Color ringColor;
  final Color dotColor;
  final Color symbolColor;

  const _ElectronShellPainter({
    required this.symbol,
    required this.shells,
    required this.nucleusColor,
    required this.ringColor,
    required this.dotColor,
    required this.symbolColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = math.min(size.width, size.height) * 0.45;
    const nucleusRadius = 21.0;

    final count = math.max(1, shells.length);
    final ringPaint = Paint()
      ..color = ringColor.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final electronPaint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill;

    for (int s = 0; s < count; s++) {
      final frac = (s + 1) / count;
      final radius =
          nucleusRadius + 12 + (maxRadius - nucleusRadius - 12) * frac;
      canvas.drawCircle(center, radius, ringPaint);

      final electrons = shells[s];
      final dotRadius = count >= 6 ? 3.1 : 3.8;
      for (int e = 0; e < electrons; e++) {
        final angle = -math.pi / 2 + (2 * math.pi * e / electrons);
        final pos = Offset(
          center.dx + radius * math.cos(angle),
          center.dy + radius * math.sin(angle),
        );
        canvas.drawCircle(pos, dotRadius, electronPaint);
      }
    }

    // Center Nucleus Circle
    final nucleusPaint = Paint()
      ..color = nucleusColor
      ..style = PaintingStyle.fill;
    final nucleusStroke = Paint()
      ..color = dotColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawCircle(center, nucleusRadius, nucleusPaint);
    canvas.drawCircle(center, nucleusRadius, nucleusStroke);

    final tp = TextPainter(
      text: TextSpan(
        text: symbol,
        style: TextStyle(
          color: symbolColor,
          fontSize: symbol.length > 2 ? 12 : 14,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _ElectronShellPainter oldDelegate) =>
      oldDelegate.symbol != symbol ||
      oldDelegate.shells.length != shells.length ||
      oldDelegate.nucleusColor != nucleusColor;
}
