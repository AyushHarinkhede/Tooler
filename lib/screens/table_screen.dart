import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../data/periodic_properties_data.dart';
import '../data/periodic_special_elements.dart';
import '../data/periodic_table_data.dart';
import '../data/reference_tables_data.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/tooler_svg_icons.dart';

enum _TableCategoryTab {
  periodic,
  multiplication,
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
      case _TableCategoryTab.periodic:
        return 'periodic';
      case _TableCategoryTab.multiplication:
        return 'multiplication';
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
      case _TableCategoryTab.periodic:
        return 'Periodic';
      case _TableCategoryTab.multiplication:
        return 'Multiply';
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
      case _TableCategoryTab.periodic:
        return Icons.science_rounded;
      case _TableCategoryTab.multiplication:
        return Icons.close_rounded;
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
/// - Side-by-side scrollable Periodic Table (all 118 elements, s/p/d/f blocks,
///   categories & state filters, Bohr shells + physical overview hover sheet,
///   & curated Special Elements SVG hover spotlight)
/// - Multiplication Tables (1 to 1,00,000) with numeric entry & suggestions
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
  _TableCategoryTab _activeTab = _TableCategoryTab.periodic;

  // Multiplication state (1 .. 100,000)
  final TextEditingController _multController = TextEditingController(text: '12');
  int _multBase = 12;
  int _multDepth = 10;
  String? _multValidationNote;

  // Periodic table filters
  final TextEditingController _ptSearchController = TextEditingController();
  String _ptQuery = '';
  String _selectedBlock = 'all'; // 'all', 's', 'p', 'd', 'f'
  String _selectedState = 'all'; // 'all', 'Solid', 'Liquid', 'Gas'
  ElementCategory? _selectedCategory;

  // Even/Odd starting pair index (1 .. 50,000 => up to 1,00,000)
  int _evenOddStartPair = 1;

  // Optional search query for Reference tables (Math, Physics, Biology, Greek...)
  final TextEditingController _refFilterController = TextEditingController();
  String _refFilterQuery = '';

  late final Map<(int row, int col), PeriodicElement> _gridLookup;
  late final Map<int, PeriodicElement> _byAtomicNumber;
  late final Map<int, SpecialElementProfile> _specialByAtomicNumber;

  @override
  void initState() {
    super.initState();
    _gridLookup = {
      for (final e in kPeriodicElements) (e.gridRow, e.gridCol): e,
    };
    _byAtomicNumber = {
      for (final e in kPeriodicElements) e.number: e,
    };
    _specialByAtomicNumber = {
      for (final s in kSpecialElementProfiles)
        if (s.atomicNumber != null) s.atomicNumber!: s,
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
                key: const ValueKey('table_body_scroll'),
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
    if (_selectedState != 'all' && e.state != _selectedState) {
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
      _selectedState != 'all' ||
      _selectedCategory != null ||
      _ptQuery.isNotEmpty;

  void _resetPeriodicFilters() {
    setState(() {
      _selectedCategory = null;
      _selectedBlock = 'all';
      _selectedState = 'all';
      _ptSearchController.clear();
    });
  }

  String _compactMassLabel(String raw) {
    return raw.replaceAll('[', '').replaceAll(']', '');
  }

  int _approxNeutrons(PeriodicElement el) {
    final cleaned = el.atomicMass.replaceAll(RegExp(r'[^0-9.]'), '');
    final mass = double.tryParse(cleaned)?.round() ?? el.number;
    return math.max(0, mass - el.number);
  }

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
        // 1. Search Bar ("Search by name, symbol or number")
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
                      '118 Elements • Swipe Groups 1–18 • Tap cell',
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
              const SizedBox(height: 8),
              // Compact physical state quick-filter strip (does not crowd UI)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final st in [
                    ('all', 'All States', null),
                    ('Solid', 'Solid', null),
                    ('Liquid', 'Liquid (2)', const Color(0xFF0EA5E9)),
                    ('Gas', 'Gas (11)', const Color(0xFFA855F7)),
                  ])
                    BouncyTap(
                      key: ValueKey('table_pt_state_${st.$1}'),
                      onTap: () {
                        SoundService().playTap();
                        setState(() {
                          _selectedState =
                              _selectedState == st.$1 && st.$1 != 'all'
                                  ? 'all'
                                  : st.$1;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _selectedState == st.$1
                              ? (st.$3 ?? theme.primary).withValues(alpha: 0.16)
                              : theme.bg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _selectedState == st.$1
                                ? (st.$3 ?? theme.primary)
                                : theme.border,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (st.$3 != null) ...[
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: st.$3,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
                            Text(
                              st.$2,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: _selectedState == st.$1
                                    ? (st.$3 ?? theme.primary)
                                    : theme.textSecondary,
                              ),
                            ),
                          ],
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
                    // Group Headers 1..18 with Period rail corner
                    Row(
                      children: [
                        SizedBox(
                          width: 22,
                          child: Text(
                            'P',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: theme.textSecondary,
                            ),
                          ),
                        ),
                        for (int col = 1; col <= 18; col++)
                          SizedBox(
                            width: 54,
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
                    const SizedBox(height: 5),
                    // Main Period Rows 1..7
                    for (int row = 1; row <= 7; row++)
                      Row(
                        children: [
                          SizedBox(
                            width: 22,
                            child: Text(
                              '$row',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: theme.textSecondary,
                              ),
                            ),
                          ),
                          for (int col = 1; col <= 18; col++)
                            _buildGridCell(theme, row, col),
                        ],
                      ),
                    const SizedBox(height: 10),
                    // Inner Transition f-block Rows (57-71 Lanthanides & 89-103 Actinides)
                    for (int row = 8; row <= 9; row++)
                      Row(
                        children: [
                          SizedBox(
                            width: 22,
                            child: Text(
                              row == 8 ? 'La' : 'Ac',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: theme.textSecondary,
                              ),
                            ),
                          ),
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

        // 4. Categories Legend & Filter Pills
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
                  if (_hasActivePeriodicFilter)
                    TextButton(
                      onPressed: _resetPeriodicFilters,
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

        const SizedBox(height: 14),

        // 5. Special Elements Trigger Button (last section in Periodic Table)
        _buildSpecialElementsButtonCard(theme),
      ],
    );
  }

  Widget _buildSpecialElementsButtonCard(StationeryTheme theme) {
    final corePreview = kSpecialElementProfiles
        .where((e) => !e.isMoreExtra)
        .toList(growable: false);

    return BouncyTap(
      key: const ValueKey('table_pt_special_elements_btn'),
      onTap: () => _openSpecialElementsHoverSheet(),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: theme.primary.withValues(alpha: 0.42),
            width: 1.3,
          ),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              theme.cardBg,
              theme.lavenderCard.withValues(alpha: 0.72),
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: theme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.primary.withValues(alpha: 0.35),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: SpecialPropertySvgIcon(
                    kind: SpecialPropertySvgKind.anodizePrism,
                    size: 21,
                    color: theme.primary,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Special Elements',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: theme.text,
                        ),
                      ),
                      Text(
                        'Curated metals, glow & smart alloys in true colours',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: theme.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Explore',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 3),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        size: 13,
                        color: Colors.white,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in corePreview)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: item.category
                          .tileColor(isDark: theme.isDark)
                          .withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: item.metalColor.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: [
                                item.metalColor,
                                item.metalSecondaryColor,
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          item.name,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: theme.bg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: theme.border),
                  ),
                  child: Text(
                    '+6 More',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: theme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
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
              (_selectedCategory == null || _selectedCategory == cat) &&
              (_selectedState == 'all' || _selectedState == 'Solid');

      return Opacity(
        opacity: matchesFilter ? 1.0 : 0.25,
        child: GestureDetector(
          onTap: () {
            SoundService().playTap();
            setState(() => _selectedCategory = cat);
          },
          child: Container(
            width: 50,
            height: 58,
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
      return const SizedBox(width: 54, height: 62);
    }

    final matches = !_hasActivePeriodicFilter || _matchesPeriodicFilters(el);
    final phaseColor = el.state == 'Liquid'
        ? const Color(0xFF0EA5E9)
        : (el.state == 'Gas' ? const Color(0xFFA855F7) : null);

    return Opacity(
      opacity: matches ? 1.0 : 0.22,
      child: GestureDetector(
        key: ValueKey('pt_elem_${el.number}'),
        onTap: () => _openElementDetailSheet(el),
        child: Container(
          width: 50,
          height: 58,
          margin: const EdgeInsets.all(2),
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${el.number}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 8.2,
                      fontWeight: FontWeight.w700,
                      color: theme.text.withValues(alpha: 0.85),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (phaseColor != null) ...[
                        Container(
                          width: 4.5,
                          height: 4.5,
                          decoration: BoxDecoration(
                            color: phaseColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 2),
                      ],
                      Text(
                        el.block,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 7.3,
                          fontWeight: FontWeight.w700,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Text(
                el.symbol,
                maxLines: 1,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w900,
                  height: 1.05,
                  color: theme.text,
                ),
              ),
              Text(
                _compactMassLabel(el.atomicMass),
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 7.1,
                  fontWeight: FontWeight.w600,
                  color: theme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openSpecialElementsHoverSheet({String? highlightId}) async {
    SoundService().playClick();
    final theme = widget.theme;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return _SpecialElementsHoverSheet(
          theme: theme,
          initialHighlightId: highlightId,
          onInspectPeriodicElement: (atomicNumber) {
            Navigator.of(ctx).pop();
            final target = _byAtomicNumber[atomicNumber];
            if (target != null) {
              _openElementDetailSheet(target);
            }
          },
        );
      },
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
            final details = kPeriodicElementDetails[current.number];
            final special = _specialByAtomicNumber[current.number];

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(modalCtx).size.height * 0.88,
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
                                  '${current.atomicMass} u',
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

                      if (special != null) ...[
                        const SizedBox(height: 10),
                        BouncyTap(
                          key: ValueKey('table_pt_elem_special_${special.id}'),
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _openSpecialElementsHoverSheet(
                              highlightId: special.id,
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: tileColor.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: special.metalColor.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              children: [
                                SpecialPropertySvgIcon(
                                  kind: special.bestPropertyIcon,
                                  size: 16,
                                  color: _readableAccent(
                                    special.metalColor,
                                    theme.isDark,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Special Element: ${special.bestPropertyTitle}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: theme.text,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.open_in_new_rounded,
                                  size: 14,
                                  color: theme.primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(height: 12),

                      // Prev / Next Element Navigation Pills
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

                      if (details != null) ...[
                        const SizedBox(height: 12),
                        // Key Physical Snapshot Bento Strip (compact & airy)
                        Row(
                          children: [
                            Expanded(
                              child: _MetricBentoCell(
                                theme: theme,
                                accent: accentColor,
                                label: 'Melting Point',
                                value: details.meltingPoint,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _MetricBentoCell(
                                theme: theme,
                                accent: accentColor,
                                label: 'Boiling Point',
                                value: details.boilingPoint,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _MetricBentoCell(
                                theme: theme,
                                accent: accentColor,
                                label: 'Density',
                                value: details.density,
                              ),
                            ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 14),

                      // Electron Shells Visualizer Card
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
                              height: 210,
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

                      // Clean Structured 2-Column Overview & Uses Card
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
                            const SizedBox(height: 12),
                            _OverviewGridPair(
                              theme: theme,
                              leftLabel: 'Atomic number',
                              leftValue: '${current.number}',
                              rightLabel: 'Protons / Electrons',
                              rightValue: '${current.number}',
                            ),
                            _OverviewGridPair(
                              theme: theme,
                              leftLabel: 'Symbol',
                              leftValue: current.symbol,
                              rightLabel: 'Approx. neutrons',
                              rightValue: '${_approxNeutrons(current)}',
                            ),
                            _OverviewGridPair(
                              theme: theme,
                              leftLabel: 'Atomic mass',
                              leftValue: current.atomicMass,
                              rightLabel: 'Standard State',
                              rightValue: current.state,
                            ),
                            _OverviewGridPair(
                              theme: theme,
                              leftLabel: 'Block',
                              leftValue: '${current.block}-block',
                              rightLabel: 'Group / Period',
                              rightValue:
                                  'Group ${current.group} • Period ${current.period}',
                            ),
                            if (details != null) ...[
                              _OverviewGridPair(
                                theme: theme,
                                leftLabel: 'Electronegativity',
                                leftValue: details.electronegativity,
                                rightLabel: 'Oxidation states',
                                rightValue: details.oxidationStates,
                              ),
                              _OverviewGridPair(
                                theme: theme,
                                leftLabel: 'Appearance',
                                leftValue: details.appearance,
                                rightLabel: 'Discovered',
                                rightValue: details.discovered,
                                showDivider: false,
                              ),
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: tileColor.withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: accentColor.withValues(alpha: 0.38),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Key Uses',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: accentColor,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      details.uses,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        height: 1.35,
                                        color: theme.text,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else
                              _OverviewGridPair(
                                theme: theme,
                                leftLabel: 'Category',
                                leftValue: current.category.label,
                                rightLabel: 'Series',
                                rightValue: current.block == 'f'
                                    ? 'Inner Transition'
                                    : 'Main / Transition',
                                showDivider: false,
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

/// Adjusts metallic hues for crisp foreground contrast in light and dark modes.
Color _readableAccent(Color color, bool isDark) {
  final hsl = HSLColor.fromColor(color);
  if (isDark) {
    final targetLightness = hsl.lightness < 0.65 ? 0.72 : hsl.lightness;
    return hsl.withLightness(targetLightness.clamp(0.60, 0.86)).toColor();
  }
  final targetLightness = hsl.lightness > 0.44 ? 0.36 : hsl.lightness;
  return hsl.withLightness(targetLightness.clamp(0.22, 0.44)).toColor();
}

class _MetricBentoCell extends StatelessWidget {
  final StationeryTheme theme;
  final Color accent;
  final String label;
  final String value;

  const _MetricBentoCell({
    required this.theme,
    required this.accent,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.border, width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _OverviewGridPair extends StatelessWidget {
  final StationeryTheme theme;
  final String leftLabel;
  final String leftValue;
  final String rightLabel;
  final String rightValue;
  final bool showDivider;

  const _OverviewGridPair({
    required this.theme,
    required this.leftLabel,
    required this.leftValue,
    required this.rightLabel,
    required this.rightValue,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _buildCell(leftLabel, leftValue),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildCell(rightLabel, rightValue),
            ),
          ],
        ),
        if (showDivider) ...[
          const SizedBox(height: 9),
          Divider(color: theme.border.withValues(alpha: 0.65), height: 1),
          const SizedBox(height: 9),
        ],
      ],
    );
  }

  Widget _buildCell(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: theme.text,
          ),
        ),
      ],
    );
  }
}

/// Standalone hover bottom sheet showcasing Special Periodic Elements &
/// Engineered Alloys with real metal & category colors, user property chips,
/// bespoke SVG icons, and an expandable "More" drawer for the 6 extra items.
class _SpecialElementsHoverSheet extends StatefulWidget {
  final StationeryTheme theme;
  final String? initialHighlightId;
  final ValueChanged<int> onInspectPeriodicElement;

  const _SpecialElementsHoverSheet({
    required this.theme,
    required this.onInspectPeriodicElement,
    this.initialHighlightId,
  });

  @override
  State<_SpecialElementsHoverSheet> createState() =>
      _SpecialElementsHoverSheetState();
}

class _SpecialElementsHoverSheetState
    extends State<_SpecialElementsHoverSheet> {
  late bool _showMore;
  final Map<String, GlobalKey> _cardKeys = {
    for (final p in kSpecialElementProfiles) p.id: GlobalKey(),
  };

  @override
  void initState() {
    super.initState();
    final highlight = widget.initialHighlightId == null
        ? null
        : kSpecialElementProfiles.cast<SpecialElementProfile?>().firstWhere(
              (e) => e?.id == widget.initialHighlightId,
              orElse: () => null,
            );
    _showMore = highlight?.isMoreExtra ?? false;

    if (highlight != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _cardKeys[highlight.id]?.currentContext;
        if (ctx != null && mounted) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 260),
            alignment: 0.12,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final coreProfiles = kSpecialElementProfiles
        .where((e) => !e.isMoreExtra)
        .toList(growable: false);
    final moreProfiles = kSpecialElementProfiles
        .where((e) => e.isMoreExtra)
        .toList(growable: false);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.90,
        ),
        child: SingleChildScrollView(
          key: const ValueKey('table_pt_special_sheet_scroll'),
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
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
                  onPressed: () => Navigator.of(context).pop(),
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
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: theme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: theme.primary.withValues(alpha: 0.35),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: SpecialPropertySvgIcon(
                      kind: SpecialPropertySvgKind.anodizePrism,
                      size: 24,
                      color: theme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Special Elements',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: theme.text,
                          ),
                        ),
                        Text(
                          'True metallic & periodic colours with signature properties',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 7 Core Special Elements
              for (final profile in coreProfiles) ...[
                _SpecialElementCard(
                  key: _cardKeys[profile.id],
                  theme: theme,
                  profile: profile,
                  isHighlighted: widget.initialHighlightId == profile.id,
                  onInspectPeriodicElement: profile.atomicNumber == null
                      ? null
                      : () => widget.onInspectPeriodicElement(
                            profile.atomicNumber!,
                          ),
                ),
                const SizedBox(height: 12),
              ],

              // "More" Toggle Button for Extra Elements & Alloys
              BouncyTap(
                key: const ValueKey('table_pt_special_more_btn'),
                onTap: () {
                  SoundService().playTap();
                  setState(() => _showMore = !_showMore);
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _showMore ? theme.lavenderCard : theme.cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: _showMore
                          ? theme.primary
                          : theme.primary.withValues(alpha: 0.4),
                      width: 1.3,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: theme.primary.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            alignment: Alignment.center,
                            child: SpecialPropertySvgIcon(
                              kind: SpecialPropertySvgKind.superconductorLoop,
                              size: 19,
                              color: theme.primary,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'More Special Metals & Alloys',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900,
                                    color: theme.text,
                                  ),
                                ),
                                Text(
                                  'Nitinol, Terfenol-D, Cobalt Alloy, Niobium, Osmium & Sodium',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: theme.primary,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _showMore ? 'Hide More' : 'More (6)',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Icon(
                                  _showMore
                                      ? Icons.keyboard_arrow_up_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (!_showMore) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final extra in moreProfiles)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.bg,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: extra.metalColor
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: extra.metalColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      extra.name,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: theme.text,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              if (_showMore) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Divider(color: theme.border),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        'EXTRA METALS & SMART ALLOYS',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                          color: theme.primary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Divider(color: theme.border),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final extra in moreProfiles) ...[
                  _SpecialElementCard(
                    key: _cardKeys[extra.id],
                    theme: theme,
                    profile: extra,
                    isHighlighted: widget.initialHighlightId == extra.id,
                    onInspectPeriodicElement: extra.atomicNumber == null
                        ? null
                        : () => widget.onInspectPeriodicElement(
                              extra.atomicNumber!,
                            ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SpecialElementCard extends StatelessWidget {
  final StationeryTheme theme;
  final SpecialElementProfile profile;
  final bool isHighlighted;
  final VoidCallback? onInspectPeriodicElement;

  const _SpecialElementCard({
    super.key,
    required this.theme,
    required this.profile,
    required this.isHighlighted,
    this.onInspectPeriodicElement,
  });

  @override
  Widget build(BuildContext context) {
    final metalAccent = _readableAccent(profile.metalColor, theme.isDark);
    final categoryFill = profile.category.tileColor(isDark: theme.isDark);
    final categoryDot = profile.category.accentDotColor();
    final emblemTextColor = profile.metalColor.computeLuminance() > 0.42
        ? const Color(0xFF0F172A)
        : Colors.white;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isHighlighted
              ? metalAccent
              : profile.metalColor.withValues(alpha: 0.48),
          width: isHighlighted ? 2.0 : 1.2,
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            profile.metalColor.withValues(alpha: theme.isDark ? 0.14 : 0.08),
            theme.cardBg,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Colored Metal Emblem + Name + Role Identity
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      profile.metalColor,
                      profile.metalSecondaryColor,
                    ],
                  ),
                  border: Border.all(
                    color: categoryDot.withValues(alpha: 0.8),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (profile.atomicNumber != null)
                      Text(
                        '${profile.atomicNumber}',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: emblemTextColor.withValues(alpha: 0.85),
                        ),
                      ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          profile.symbol,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: profile.symbol.length > 3 ? 13 : 19,
                            fontWeight: FontWeight.w900,
                            color: emblemTextColor,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile.name,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      profile.importanceIdentity,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: metalAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 9),

          // True Metallic Shade & Periodic Family Colour Badges (full card width)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: theme.bg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: profile.metalColor.withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [
                            profile.metalColor,
                            profile.metalSecondaryColor,
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        profile.metalColorName,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: categoryFill,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: categoryDot.withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: categoryDot,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        profile.identityBadge,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // 2. Listed Element Properties Below Header (each with custom SVG icon)
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final prop in profile.properties)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: profile.metalColor
                        .withValues(alpha: theme.isDark ? 0.16 : 0.11),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: profile.metalColor.withValues(alpha: 0.42),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SpecialPropertySvgIcon(
                        kind: prop.icon,
                        size: 14,
                        color: metalAccent,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          prop.label,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),

          const SizedBox(height: 10),

          // 3. Best Property Callout Panel with Prominent Custom SVG Icon
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: categoryFill.withValues(alpha: theme.isDark ? 0.45 : 0.55),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: categoryDot.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: theme.cardBg.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: metalAccent.withValues(alpha: 0.45),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: SpecialPropertySvgIcon(
                    kind: profile.bestPropertyIcon,
                    size: 20,
                    color: metalAccent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'BEST PROPERTY',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.7,
                          color: metalAccent,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        profile.bestPropertyTitle,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                          color: theme.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        profile.bestPropertyDetail,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.2,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 9),

          // 4. Real-World Applications + Optional Jump to Bohr Shells
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  'Uses: ${profile.keyApplications}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: theme.textSecondary,
                  ),
                ),
              ),
              if (onInspectPeriodicElement != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  key: ValueKey('table_pt_special_bohr_${profile.id}'),
                  onPressed: onInspectPeriodicElement,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    'Bohr & Data >',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: metalAccent,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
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
