/// Generic multi-column row for structured Math, Science, Roman, Binary & Greek tables.
class ReferenceTableRow {
  final List<String> cells;
  final String? badge;

  const ReferenceTableRow(this.cells, {this.badge});
}

/// Titled tabular dataset with column headers and rows.
class ReferenceTableDataset {
  final String id;
  final String title;
  final String subtitle;
  final List<String> columns;
  final List<ReferenceTableRow> rows;

  const ReferenceTableDataset({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.columns,
    required this.rows,
  });
}

/// Structured Multiplication Table entry.
class MultiplicationEntry {
  final int base;
  final int multiplier;
  final int product;

  const MultiplicationEntry({
    required this.base,
    required this.multiplier,
    required this.product,
  });
}

/// Unified repository supplying Multiplication (`1..100,000`), Roman, Binary,
/// Greek Alphabet, Even/Odd, Math, Physics, and Biology reference tables.
class ReferenceTablesRepository {
  static const int maxMultiplicationBase = 100000;

  static const List<int> multiplicationSuggestions = [
    2,
    5,
    12,
    15,
    17,
    19,
    25,
    50,
    99,
    100,
    1000,
    10000,
    100000,
  ];

  static List<MultiplicationEntry> buildMultiplicationTable(
    int base, {
    int maxMultiplier = 10,
  }) {
    final safeBase = base.clamp(1, maxMultiplicationBase);
    final safeCount = maxMultiplier.clamp(1, 50);
    return List<MultiplicationEntry>.generate(
      safeCount,
      (i) => MultiplicationEntry(
        base: safeBase,
        multiplier: i + 1,
        product: safeBase * (i + 1),
      ),
      growable: false,
    );
  }

  /// Converts 1..100,000 to Roman numerals (with Unicode vinculum combining
  /// overline `\u0304` for values >= 4,000).
  static String toRomanNumeral(int value) {
    if (value <= 0) return 'N/A';
    final buf = StringBuffer();
    var rem = value;

    const vinculumMap = [
      (100000, 'C\u0304'),
      (90000, 'X\u0304C\u0304'),
      (50000, 'L\u0304'),
      (40000, 'X\u0304L\u0304'),
      (10000, 'X\u0304'),
      (9000, 'I\u0304X\u0304'),
      (5000, 'V\u0304'),
      (4000, 'I\u0304V\u0304'),
    ];
    for (final (v, sym) in vinculumMap) {
      while (rem >= v) {
        buf.write(sym);
        rem -= v;
      }
    }

    const classicMap = [
      (1000, 'M'),
      (900, 'CM'),
      (500, 'D'),
      (400, 'CD'),
      (100, 'C'),
      (90, 'XC'),
      (50, 'L'),
      (40, 'XL'),
      (10, 'X'),
      (9, 'IX'),
      (5, 'V'),
      (4, 'IV'),
      (1, 'I'),
    ];
    for (final (v, sym) in classicMap) {
      while (rem >= v) {
        buf.write(sym);
        rem -= v;
      }
    }
    return buf.toString();
  }

  static String formatIndian(int value) {
    final s = value.toString();
    if (s.length <= 3) return s;
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    return '${groups.join(',')},$last3';
  }

  // ===========================================================================
  // ROMAN NUMERAL TABLES
  // ===========================================================================
  static List<ReferenceTableDataset> buildRomanTables() {
    final oneToTwenty = List<ReferenceTableRow>.generate(20, (i) {
      final n = i + 1;
      return ReferenceTableRow(['$n', toRomanNumeral(n)]);
    });

    final tensAndHundreds = [
      for (final n in [
        10, 20, 30, 40, 50, 60, 70, 80, 90, 100,
        200, 300, 400, 500, 600, 700, 800, 900, 1000,
      ])
        ReferenceTableRow(['$n', toRomanNumeral(n)]),
    ];

    final thousands = [
      for (final n in [
        1000, 2000, 3000, 4000, 5000, 10000, 25000, 50000, 100000,
      ])
        ReferenceTableRow([
          formatIndian(n),
          toRomanNumeral(n),
          n >= 4000 ? 'Vinculum (×1,000 bar)' : 'Standard M repeat',
        ]),
    ];

    return [
      const ReferenceTableDataset(
        id: 'roman_symbols',
        title: '7 Base Symbols & Subtractive Rules',
        subtitle: 'Core Roman letters and large-number overline bars',
        columns: ['Symbol', 'Value', 'Rule Note'],
        rows: [
          ReferenceTableRow(['I', '1', 'Max 3 repeats (III)']),
          ReferenceTableRow(['IV', '4', 'Subtractive (5 - 1)']),
          ReferenceTableRow(['V', '5', 'Never repeated']),
          ReferenceTableRow(['IX', '9', 'Subtractive (10 - 1)']),
          ReferenceTableRow(['X', '10', 'Max 3 repeats (XXX)']),
          ReferenceTableRow(['L', '50', 'Never repeated']),
          ReferenceTableRow(['C', '100', 'Centum (max 3 repeats)']),
          ReferenceTableRow(['D', '500', 'Never repeated']),
          ReferenceTableRow(['M', '1,000', 'Mille']),
          ReferenceTableRow(['V\u0304 / X\u0304 / C\u0304', '5K / 10K / 100K', 'Overline multiplies by 1,000']),
        ],
      ),
      ReferenceTableDataset(
        id: 'roman_1_20',
        title: 'Roman Numbers 1 to 20',
        subtitle: 'Everyday foundational Roman numerals',
        columns: ['Decimal', 'Roman Numeral'],
        rows: oneToTwenty,
      ),
      ReferenceTableDataset(
        id: 'roman_tens_hundreds',
        title: 'Tens & Hundreds (10 to 1,000)',
        subtitle: 'Key decade and century milestones',
        columns: ['Decimal', 'Roman Numeral'],
        rows: tensAndHundreds,
      ),
      ReferenceTableDataset(
        id: 'roman_large',
        title: 'Large Roman Milestones (1,000 to 1,00,000)',
        subtitle: 'Standard M notation and Vinculum bar system',
        columns: ['Decimal', 'Roman', 'Notation'],
        rows: thousands,
      ),
    ];
  }

  // ===========================================================================
  // BINARY & DIGITAL BASE TABLES
  // ===========================================================================
  static List<ReferenceTableDataset> buildBinaryTables() {
    final zeroToThirtyOne = List<ReferenceTableRow>.generate(32, (n) {
      return ReferenceTableRow([
        '$n',
        n.toRadixString(2).padLeft(5, '0'),
        n.toRadixString(8),
        '0x${n.toRadixString(16).toUpperCase().padLeft(2, '0')}',
      ]);
    });

    final powersOfTwo = List<ReferenceTableRow>.generate(17, (exp) {
      final val = 1 << exp;
      return ReferenceTableRow([
        '2^$exp',
        formatIndian(val),
        '1${'0' * exp}',
      ]);
    });

    return [
      ReferenceTableDataset(
        id: 'binary_0_31',
        title: 'Decimal -> Binary / Octal / Hex (0–31)',
        subtitle: 'Core 5-bit binary counting and programmer base conversions',
        columns: ['Dec', 'Binary', 'Oct', 'Hex'],
        rows: zeroToThirtyOne,
      ),
      ReferenceTableDataset(
        id: 'binary_powers',
        title: 'Powers of 2 (2⁰ to 2¹⁶)',
        subtitle: 'Fundamental bit weights and memory addressing boundaries',
        columns: ['Power', 'Decimal Value', 'Binary Pattern'],
        rows: powersOfTwo,
      ),
      const ReferenceTableDataset(
        id: 'logic_gates',
        title: 'Boolean Logic Gates Truth Table',
        subtitle: 'All 2-input fundamental digital logic gates (Inputs: 00, 01, 10, 11)',
        columns: ['Gate', 'Expression', '00 / 01 / 10 / 11'],
        rows: [
          ReferenceTableRow(['AND', 'A · B', '0 / 0 / 0 / 1']),
          ReferenceTableRow(['OR', 'A + B', '0 / 1 / 1 / 1']),
          ReferenceTableRow(['NAND', '(A · B)\'', '1 / 1 / 1 / 0']),
          ReferenceTableRow(['NOR', '(A + B)\'', '1 / 0 / 0 / 0']),
          ReferenceTableRow(['XOR', 'A ⊕ B', '0 / 1 / 1 / 0']),
          ReferenceTableRow(['XNOR', '(A ⊕ B)\'', '1 / 0 / 0 / 1']),
          ReferenceTableRow(['NOT (A)', 'A\'', 'Inverts 0 -> 1, 1 -> 0']),
        ],
      ),
    ];
  }

  // ===========================================================================
  // GREEK ALPHABET TABLE (ALPHA, BETA, GAMMA, DELTA ... OMEGA)
  // ===========================================================================
  static const List<ReferenceTableDataset> greekTables = [
    ReferenceTableDataset(
      id: 'greek_alphabet',
      title: 'Greek Alphabet (Α α to Ω ω)',
      subtitle: 'All 24 letters used in Mathematics, Physics & Engineering',
      columns: ['Symbol', 'Name', 'Common Math / Science Use'],
      rows: [
        ReferenceTableRow(['Α  α', 'Alpha', 'Angles, Alpha particle (He²⁺), Thermal expansion']),
        ReferenceTableRow(['Β  β', 'Beta', 'Beta particle (e⁻/e⁺), Angles, Beta function']),
        ReferenceTableRow(['Γ  γ', 'Gamma', 'Gamma ray photon, Lorentz factor, Gamma fn']),
        ReferenceTableRow(['Δ  δ', 'Delta', 'Difference / Change (Δx), Dirac delta, Step']),
        ReferenceTableRow(['Ε  ε', 'Epsilon', 'Permittivity (ε₀), Small error bound, Strain']),
        ReferenceTableRow(['Ζ  ζ', 'Zeta', 'Damping ratio, Riemann zeta ζ(s)']),
        ReferenceTableRow(['Η  η', 'Eta', 'Efficiency (η), Dynamic viscosity, Refractive index']),
        ReferenceTableRow(['Θ  θ', 'Theta', 'Plane angle θ, Temperature, Potential temperature']),
        ReferenceTableRow(['Ι  ι', 'Iota', 'Imaginary unit (in EE/some texts), Inclusion map']),
        ReferenceTableRow(['Κ  κ', 'Kappa', 'Dielectric constant, Curvature, Thermal cond.']),
        ReferenceTableRow(['Λ  λ', 'Lambda', 'Wavelength (λ), Eigenvalue, Decay constant']),
        ReferenceTableRow(['Μ  μ', 'Mu', 'Micro (10⁻⁶), Friction coeff., Permeability, Mean']),
        ReferenceTableRow(['Ν  ν', 'Nu', 'Frequency (ν = c/λ), Neutrino, Kinematic viscosity']),
        ReferenceTableRow(['Ξ  ξ', 'Xi', 'Damping parameter, Extent of reaction, Random var']),
        ReferenceTableRow(['Ο  ο', 'Omicron', 'Big-O asymptotic complexity (O(n))']),
        ReferenceTableRow(['Π  π', 'Pi', '3.14159... Ratio, Osmotic pressure, Product ∏']),
        ReferenceTableRow(['Ρ  ρ', 'Rho', 'Density (ρ = m/V), Electrical resistivity, Polar r']),
        ReferenceTableRow(['Σ  σ / ς', 'Sigma', 'Summation (∑), Std deviation (σ), Stress / Conductivity']),
        ReferenceTableRow(['Τ  τ', 'Tau', 'Torque (τ = r×F), Time constant, Proper time, 2π']),
        ReferenceTableRow(['Υ  υ', 'Upsilon', 'Upsilon meson particle, Stoichiometric notation']),
        ReferenceTableRow(['Φ  φ', 'Phi', 'Magnetic flux (Φ), Golden ratio, Work function']),
        ReferenceTableRow(['Χ  χ', 'Chi', 'Chi-square distribution (χ²), Susceptibility']),
        ReferenceTableRow(['Ψ  ψ', 'Psi', 'Quantum wave function (ψ), Water potential']),
        ReferenceTableRow(['Ω  ω', 'Omega', 'Ohm unit (Ω), Angular velocity (ω = 2πf), Solid angle']),
      ],
    ),
  ];

  // ===========================================================================
  // EVEN & ODD NUMBERS TABLE + PARITY RULES
  // ===========================================================================
  static List<ReferenceTableDataset> buildEvenOddTables({int startPairIndex = 1}) {
    final safeStart = startPairIndex.clamp(1, 50000);
    final pairs = List<ReferenceTableRow>.generate(25, (i) {
      final n = safeStart + i;
      final oddVal = 2 * n - 1;
      final evenVal = 2 * n;
      return ReferenceTableRow([
        '#$n',
        formatIndian(oddVal),
        formatIndian(evenVal),
      ]);
    });

    return [
      ReferenceTableDataset(
        id: 'even_odd_pairs',
        title: 'Odd vs Even Sequence (Pairs #$safeStart–#${safeStart + 24})',
        subtitle: 'Odd = 2n - 1 (ends in 1,3,5,7,9) • Even = 2n (ends in 0,2,4,6,8)',
        columns: ['Index', 'Odd (2n - 1)', 'Even (2n)'],
        rows: pairs,
      ),
      const ReferenceTableDataset(
        id: 'parity_rules',
        title: 'Even & Odd Arithmetic Laws',
        subtitle: 'Exact parity outcomes for addition, subtraction & multiplication',
        columns: ['Operation', 'Rule', 'Result Parity'],
        rows: [
          ReferenceTableRow(['Even + Even', 'e.g. 4 + 6 = 10', 'EVEN']),
          ReferenceTableRow(['Even + Odd', 'e.g. 4 + 5 = 9', 'ODD']),
          ReferenceTableRow(['Odd + Odd', 'e.g. 3 + 5 = 8', 'EVEN']),
          ReferenceTableRow(['Even × Even', 'e.g. 4 × 6 = 24', 'EVEN']),
          ReferenceTableRow(['Even × Odd', 'e.g. 4 × 5 = 20', 'EVEN']),
          ReferenceTableRow(['Odd × Odd', 'e.g. 3 × 5 = 15', 'ODD']),
          ReferenceTableRow(['Zero (0)', '0 ÷ 2 = 0 (rem 0)', 'EVEN']),
        ],
      ),
    ];
  }

  // ===========================================================================
  // MATHEMATICS REFERENCE TABLES
  // ===========================================================================
  static List<ReferenceTableDataset> buildMathTables() {
    final squaresCubes = List<ReferenceTableRow>.generate(25, (i) {
      final n = i + 1;
      return ReferenceTableRow([
        '$n',
        '${n * n}',
        '${n * n * n}',
      ]);
    });

    return [
      ReferenceTableDataset(
        id: 'math_squares_cubes',
        title: 'Squares (n²) & Cubes (n³) — 1 to 25',
        subtitle: 'Fast mental-math powers table',
        columns: ['n', 'n² (Square)', 'n³ (Cube)'],
        rows: squaresCubes,
      ),
      const ReferenceTableDataset(
        id: 'math_trig',
        title: 'Trigonometric Exact Values (0°–90°)',
        subtitle: 'Standard angles in degrees & radians',
        columns: ['Angle', 'sin θ', 'cos θ', 'tan θ'],
        rows: [
          ReferenceTableRow(['0° (0)', '0', '1', '0']),
          ReferenceTableRow(['30° (π/6)', '1/2 (0.5)', '√3/2 (0.866)', '1/√3 (0.577)']),
          ReferenceTableRow(['45° (π/4)', '1/√2 (0.707)', '1/√2 (0.707)', '1']),
          ReferenceTableRow(['60° (π/3)', '√3/2 (0.866)', '1/2 (0.5)', '√3 (1.732)']),
          ReferenceTableRow(['90° (π/2)', '1', '0', 'Undefined (∞)']),
        ],
      ),
      const ReferenceTableDataset(
        id: 'math_primes',
        title: 'All 25 Prime Numbers under 100',
        subtitle: 'Divisible only by 1 and themselves (2 is the only even prime)',
        columns: ['Decade', 'Prime Numbers'],
        rows: [
          ReferenceTableRow(['1 – 10', '2, 3, 5, 7']),
          ReferenceTableRow(['11 – 30', '11, 13, 17, 19, 23, 29']),
          ReferenceTableRow(['31 – 50', '31, 37, 41, 43, 47']),
          ReferenceTableRow(['51 – 70', '53, 59, 61, 67']),
          ReferenceTableRow(['71 – 100', '71, 73, 79, 83, 89, 97']),
        ],
      ),
      const ReferenceTableDataset(
        id: 'math_si_prefixes',
        title: 'Metric / SI Scale Prefixes',
        subtitle: 'Powers of 10 from Giga/Mega down to Nano/Pico',
        columns: ['Prefix', 'Symbol', 'Factor'],
        rows: [
          ReferenceTableRow(['Tera', 'T', '10¹²']),
          ReferenceTableRow(['Giga', 'G', '10⁹']),
          ReferenceTableRow(['Mega', 'M', '10⁶']),
          ReferenceTableRow(['Kilo', 'k', '10³']),
          ReferenceTableRow(['Centi', 'c', '10⁻²']),
          ReferenceTableRow(['Milli', 'm', '10⁻³']),
          ReferenceTableRow(['Micro', 'μ', '10⁻⁶']),
          ReferenceTableRow(['Nano', 'n', '10⁻⁹']),
          ReferenceTableRow(['Pico', 'p', '10⁻¹²']),
          ReferenceTableRow(['Femto', 'f', '10⁻¹⁵']),
        ],
      ),
    ];
  }

  // ===========================================================================
  // PHYSICS REFERENCE TABLES
  // ===========================================================================
  static const List<ReferenceTableDataset> physicsTables = [
    ReferenceTableDataset(
      id: 'physics_constants',
      title: 'Fundamental Physical Constants (CODATA)',
      subtitle: 'Exact & precision universal physics constants',
      columns: ['Constant', 'Symbol', 'Value & Units'],
      rows: [
        ReferenceTableRow(['Speed of Light', 'c', '299,792,458 m/s (≈ 3×10⁸)']),
        ReferenceTableRow(['Gravitation Constant', 'G', '6.674 × 10⁻¹¹ N·m²/kg²']),
        ReferenceTableRow(['Planck Constant', 'h', '6.626 × 10⁻³⁴ J·s']),
        ReferenceTableRow(['Elementary Charge', 'e', '1.602 × 10⁻¹⁹ C']),
        ReferenceTableRow(['Avogadro Constant', 'Nₐ', '6.022 × 10²³ mol⁻¹']),
        ReferenceTableRow(['Boltzmann Constant', 'kB', '1.381 × 10⁻²³ J/K']),
        ReferenceTableRow(['Ideal Gas Constant', 'R', '8.314 J/(mol·K)']),
        ReferenceTableRow(['Standard Gravity', 'g', '9.80665 m/s²']),
        ReferenceTableRow(['Vacuum Permittivity', 'ε₀', '8.854 × 10⁻¹² F/m']),
        ReferenceTableRow(['Electron Mass', 'me', '9.109 × 10⁻³¹ kg']),
      ],
    ),
    ReferenceTableDataset(
      id: 'physics_si_units',
      title: 'SI Derived Quantities & Units',
      subtitle: 'Common quantities, unit symbols & base SI dimensions',
      columns: ['Quantity', 'Unit (Sym)', 'Formula / Base'],
      rows: [
        ReferenceTableRow(['Force', 'Newton (N)', 'kg·m/s² (F = ma)']),
        ReferenceTableRow(['Energy / Work', 'Joule (J)', 'N·m = kg·m²/s²']),
        ReferenceTableRow(['Power', 'Watt (W)', 'J/s (P = V·I)']),
        ReferenceTableRow(['Pressure', 'Pascal (Pa)', 'N/m² = kg/(m·s²)']),
        ReferenceTableRow(['Frequency', 'Hertz (Hz)', 's⁻¹']),
        ReferenceTableRow(['Voltage', 'Volt (V)', 'J/C = W/A']),
        ReferenceTableRow(['Resistance', 'Ohm (Ω)', 'V/A']),
        ReferenceTableRow(['Magnetic Flux Density', 'Tesla (T)', 'Wb/m² = kg/(A·s²)']),
      ],
    ),
    ReferenceTableDataset(
      id: 'physics_em_spectrum',
      title: 'Electromagnetic Spectrum & Refractive Indices',
      subtitle: 'Key wavebands ordered from longest to shortest wavelength',
      columns: ['Band / Medium', 'Wavelength / n', 'Notes / Speed'],
      rows: [
        ReferenceTableRow(['Radio & TV Waves', '> 1 mm', 'Communications / FM / 5G sub-6']),
        ReferenceTableRow(['Microwaves', '1 mm – 1 m', 'Radar, Wi-Fi, Satellite, Cooking']),
        ReferenceTableRow(['Infrared (IR)', '700 nm – 1 mm', 'Thermal radiation, Remote sensors']),
        ReferenceTableRow(['Visible Light', '380 – 700 nm', 'Violet (380nm) -> Red (700nm)']),
        ReferenceTableRow(['Ultraviolet (UV)', '10 – 380 nm', 'Sterilization, Vitamin D synthesis']),
        ReferenceTableRow(['X-Rays', '0.01 – 10 nm', 'Medical imaging, Crystallography']),
        ReferenceTableRow(['Gamma Rays', '< 0.01 nm', 'Nuclear decay, Highest energy']),
        ReferenceTableRow(['Water (n)', 'n = 1.333', 'Sound: ~1,482 m/s (20°C)']),
        ReferenceTableRow(['Diamond (n)', 'n = 2.417', 'Total internal reflection brilliance']),
      ],
    ),
  ];

  // ===========================================================================
  // BIOLOGY REFERENCE TABLES
  // ===========================================================================
  static const List<ReferenceTableDataset> biologyTables = [
    ReferenceTableDataset(
      id: 'bio_blood_groups',
      title: 'Human Blood Group Compatibility (ABO / Rh)',
      subtitle: 'O⁻ is Universal RBC Donor • AB⁺ is Universal RBC Recipient',
      columns: ['Blood Type', 'Can Donate RBC To', 'Can Receive RBC From'],
      rows: [
        ReferenceTableRow(['O⁻', 'All Blood Types (Universal Donor)', 'O⁻ only']),
        ReferenceTableRow(['O⁺', 'O⁺, A⁺, B⁺, AB⁺', 'O⁺, O⁻']),
        ReferenceTableRow(['A⁻', 'A⁻, A⁺, AB⁻, AB⁺', 'A⁻, O⁻']),
        ReferenceTableRow(['A⁺', 'A⁺, AB⁺', 'A⁺, A⁻, O⁺, O⁻']),
        ReferenceTableRow(['B⁻', 'B⁻, B⁺, AB⁻, AB⁺', 'B⁻, O⁻']),
        ReferenceTableRow(['B⁺', 'B⁺, AB⁺', 'B⁺, B⁻, O⁺, O⁻']),
        ReferenceTableRow(['AB⁻', 'AB⁻, AB⁺', 'AB⁻, A⁻, B⁻, O⁻']),
        ReferenceTableRow(['AB⁺', 'AB⁺ only', 'All Types (Universal Recipient)']),
      ],
    ),
    ReferenceTableDataset(
      id: 'bio_vitamins',
      title: 'Essential Vitamins & Deficiency Disorders',
      subtitle: 'Fat-soluble (A, D, E, K) and Water-soluble (B-complex, C)',
      columns: ['Vitamin', 'Chemical Name', 'Deficiency Condition'],
      rows: [
        ReferenceTableRow(['Vitamin A', 'Retinol', 'Night blindness, Xerophthalmia']),
        ReferenceTableRow(['Vitamin B1', 'Thiamine', 'Beriberi']),
        ReferenceTableRow(['Vitamin B2', 'Riboflavin', 'Cheilosis, Cracked lips']),
        ReferenceTableRow(['Vitamin B3', 'Niacin', 'Pellagra']),
        ReferenceTableRow(['Vitamin B9', 'Folic Acid', 'Megaloblastic anemia']),
        ReferenceTableRow(['Vitamin B12', 'Cobalamin', 'Pernicious anemia']),
        ReferenceTableRow(['Vitamin C', 'Ascorbic Acid', 'Scurvy (bleeding gums)']),
        ReferenceTableRow(['Vitamin D', 'Calciferol', 'Rickets / Osteomalacia']),
        ReferenceTableRow(['Vitamin E', 'Tocopherol', 'Hemolytic anemia, Nerve weakness']),
        ReferenceTableRow(['Vitamin K', 'Phylloquinone', 'Delayed blood clotting']),
      ],
    ),
    ReferenceTableDataset(
      id: 'bio_genetics_cell',
      title: 'DNA/RNA Bases, Cell Organelles & Clinical Vitals',
      subtitle: 'Core molecular biology and human physiology values',
      columns: ['Item', 'Category', 'Key Function / Normal Value'],
      rows: [
        ReferenceTableRow(['Adenine (A) ↔ Thymine (T)', 'DNA Base Pair', '2 Hydrogen bonds (A↔U in RNA)']),
        ReferenceTableRow(['Guanine (G) ↔ Cytosine (C)', 'DNA/RNA Pair', '3 Hydrogen bonds (stronger pair)']),
        ReferenceTableRow(['AUG / UAA, UAG, UGA', 'mRNA Codons', 'Start (Methionine) / Stop Codons']),
        ReferenceTableRow(['Mitochondria', 'Organelle', 'ATP synthesis (Powerhouse), Own mtDNA']),
        ReferenceTableRow(['Ribosome (70S / 80S)', 'Organelle', 'Protein synthesis (Translation)']),
        ReferenceTableRow(['Lysosome', 'Organelle', 'Hydrolytic enzyme digestion']),
        ReferenceTableRow(['Chloroplast', 'Plant Organelle', 'Photosynthesis (Chlorophyll, Stroma)']),
        ReferenceTableRow(['Human Body Temp / pH', 'Physiology', '37.0 °C (98.6 °F) • Blood pH 7.35–7.45']),
        ReferenceTableRow(['Normal Heart Rate / BP', 'Physiology', '60–100 bpm • ~120/80 mmHg • SpO₂ 95–100%']),
      ],
    ),
  ];
}
