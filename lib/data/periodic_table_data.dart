import 'package:flutter/material.dart';

/// Standard chemical family classification matching the reference categories.
enum ElementCategory {
  alkaliMetal,
  alkalineEarth,
  transitionMetal,
  postTransition,
  metalloid,
  nonmetal,
  halogen,
  nobleGas,
  lanthanide,
  actinide,
  unknown,
}

extension ElementCategoryX on ElementCategory {
  String get label {
    switch (this) {
      case ElementCategory.alkaliMetal:
        return 'Alkali metal';
      case ElementCategory.alkalineEarth:
        return 'Alkaline earth metal';
      case ElementCategory.transitionMetal:
        return 'Transition metal';
      case ElementCategory.postTransition:
        return 'Post-transition metal';
      case ElementCategory.metalloid:
        return 'Metalloid';
      case ElementCategory.nonmetal:
        return 'Nonmetal';
      case ElementCategory.halogen:
        return 'Halogen';
      case ElementCategory.nobleGas:
        return 'Noble gas';
      case ElementCategory.lanthanide:
        return 'Lanthanide';
      case ElementCategory.actinide:
        return 'Actinide';
      case ElementCategory.unknown:
        return 'Unknown properties';
    }
  }

  /// Dark-mode / rich tile fill color inspired by the screenshots while harmonizing
  /// across light and dark stationery modes.
  Color tileColor({required bool isDark}) {
    switch (this) {
      case ElementCategory.alkaliMetal:
        return isDark ? const Color(0xFF6B242B) : const Color(0xFFFEE2E2);
      case ElementCategory.alkalineEarth:
        return isDark ? const Color(0xFF624224) : const Color(0xFFFFEDD5);
      case ElementCategory.transitionMetal:
        return isDark ? const Color(0xFF56511A) : const Color(0xFFFEF3C7);
      case ElementCategory.postTransition:
        return isDark ? const Color(0xFF335224) : const Color(0xFFDCFCE7);
      case ElementCategory.metalloid:
        return isDark ? const Color(0xFF1A4D43) : const Color(0xFFCCFBF1);
      case ElementCategory.nonmetal:
        return isDark ? const Color(0xFF1F4C6E) : const Color(0xFFDBEAFE);
      case ElementCategory.halogen:
        return isDark ? const Color(0xFF28356D) : const Color(0xFFE0E7FF);
      case ElementCategory.nobleGas:
        return isDark ? const Color(0xFF472C6E) : const Color(0xFFEDE9FE);
      case ElementCategory.lanthanide:
        return isDark ? const Color(0xFF642159) : const Color(0xFFFCE7F3);
      case ElementCategory.actinide:
        return isDark ? const Color(0xFF5D3529) : const Color(0xFFF5E6DE);
      case ElementCategory.unknown:
        return isDark ? const Color(0xFF3F4147) : const Color(0xFFF1F5F9);
    }
  }

  Color accentDotColor() {
    switch (this) {
      case ElementCategory.alkaliMetal:
        return const Color(0xFFEF4444);
      case ElementCategory.alkalineEarth:
        return const Color(0xFFF97316);
      case ElementCategory.transitionMetal:
        return const Color(0xFFEAB308);
      case ElementCategory.postTransition:
        return const Color(0xFF22C55E);
      case ElementCategory.metalloid:
        return const Color(0xFF14B8A6);
      case ElementCategory.nonmetal:
        return const Color(0xFF3B82F6);
      case ElementCategory.halogen:
        return const Color(0xFF6366F1);
      case ElementCategory.nobleGas:
        return const Color(0xFFA855F7);
      case ElementCategory.lanthanide:
        return const Color(0xFFEC4899);
      case ElementCategory.actinide:
        return const Color(0xFFC26D4A);
      case ElementCategory.unknown:
        return const Color(0xFF94A3B8);
    }
  }
}

/// Complete record for a chemical element (`1 H` through `118 Og`).
class PeriodicElement {
  final int number;
  final String symbol;
  final String name;
  final String atomicMass;
  final ElementCategory category;
  final String block; // 's', 'p', 'd', or 'f'
  final int period;
  final int group; // 1..18 (3 for f-block lanthanides/actinides in main group convention)
  final int gridRow; // 1..7 for main body, 8 for Lanthanides, 9 for Actinides
  final int gridCol; // 1..18
  final List<int> shells;
  final String electronConfig;
  final String state;

  const PeriodicElement({
    required this.number,
    required this.symbol,
    required this.name,
    required this.atomicMass,
    required this.category,
    required this.block,
    required this.period,
    required this.group,
    required this.gridRow,
    required this.gridCol,
    required this.shells,
    required this.electronConfig,
    this.state = 'Solid',
  });
}

/// Complete IUPAC 118-Element Periodic Table dataset.
const List<PeriodicElement> kPeriodicElements = [
  // Period 1
  PeriodicElement(number: 1, symbol: 'H', name: 'Hydrogen', atomicMass: '1.008', category: ElementCategory.nonmetal, block: 's', period: 1, group: 1, gridRow: 1, gridCol: 1, shells: [1], electronConfig: '1s¹', state: 'Gas'),
  PeriodicElement(number: 2, symbol: 'He', name: 'Helium', atomicMass: '4.0026', category: ElementCategory.nobleGas, block: 's', period: 1, group: 18, gridRow: 1, gridCol: 18, shells: [2], electronConfig: '1s²', state: 'Gas'),

  // Period 2
  PeriodicElement(number: 3, symbol: 'Li', name: 'Lithium', atomicMass: '6.94', category: ElementCategory.alkaliMetal, block: 's', period: 2, group: 1, gridRow: 2, gridCol: 1, shells: [2, 1], electronConfig: '[He] 2s¹'),
  PeriodicElement(number: 4, symbol: 'Be', name: 'Beryllium', atomicMass: '9.0122', category: ElementCategory.alkalineEarth, block: 's', period: 2, group: 2, gridRow: 2, gridCol: 2, shells: [2, 2], electronConfig: '[He] 2s²'),
  PeriodicElement(number: 5, symbol: 'B', name: 'Boron', atomicMass: '10.81', category: ElementCategory.metalloid, block: 'p', period: 2, group: 13, gridRow: 2, gridCol: 13, shells: [2, 3], electronConfig: '[He] 2s² 2p¹'),
  PeriodicElement(number: 6, symbol: 'C', name: 'Carbon', atomicMass: '12.011', category: ElementCategory.nonmetal, block: 'p', period: 2, group: 14, gridRow: 2, gridCol: 14, shells: [2, 4], electronConfig: '[He] 2s² 2p²'),
  PeriodicElement(number: 7, symbol: 'N', name: 'Nitrogen', atomicMass: '14.007', category: ElementCategory.nonmetal, block: 'p', period: 2, group: 15, gridRow: 2, gridCol: 15, shells: [2, 5], electronConfig: '[He] 2s² 2p³', state: 'Gas'),
  PeriodicElement(number: 8, symbol: 'O', name: 'Oxygen', atomicMass: '15.999', category: ElementCategory.nonmetal, block: 'p', period: 2, group: 16, gridRow: 2, gridCol: 16, shells: [2, 6], electronConfig: '[He] 2s² 2p⁴', state: 'Gas'),
  PeriodicElement(number: 9, symbol: 'F', name: 'Fluorine', atomicMass: '18.998', category: ElementCategory.halogen, block: 'p', period: 2, group: 17, gridRow: 2, gridCol: 17, shells: [2, 7], electronConfig: '[He] 2s² 2p⁵', state: 'Gas'),
  PeriodicElement(number: 10, symbol: 'Ne', name: 'Neon', atomicMass: '20.180', category: ElementCategory.nobleGas, block: 'p', period: 2, group: 18, gridRow: 2, gridCol: 18, shells: [2, 8], electronConfig: '[He] 2s² 2p⁶', state: 'Gas'),

  // Period 3
  PeriodicElement(number: 11, symbol: 'Na', name: 'Sodium', atomicMass: '22.990', category: ElementCategory.alkaliMetal, block: 's', period: 3, group: 1, gridRow: 3, gridCol: 1, shells: [2, 8, 1], electronConfig: '[Ne] 3s¹'),
  PeriodicElement(number: 12, symbol: 'Mg', name: 'Magnesium', atomicMass: '24.305', category: ElementCategory.alkalineEarth, block: 's', period: 3, group: 2, gridRow: 3, gridCol: 2, shells: [2, 8, 2], electronConfig: '[Ne] 3s²'),
  PeriodicElement(number: 13, symbol: 'Al', name: 'Aluminium', atomicMass: '26.982', category: ElementCategory.postTransition, block: 'p', period: 3, group: 13, gridRow: 3, gridCol: 13, shells: [2, 8, 3], electronConfig: '[Ne] 3s² 3p¹'),
  PeriodicElement(number: 14, symbol: 'Si', name: 'Silicon', atomicMass: '28.085', category: ElementCategory.metalloid, block: 'p', period: 3, group: 14, gridRow: 3, gridCol: 14, shells: [2, 8, 4], electronConfig: '[Ne] 3s² 3p²'),
  PeriodicElement(number: 15, symbol: 'P', name: 'Phosphorus', atomicMass: '30.974', category: ElementCategory.nonmetal, block: 'p', period: 3, group: 15, gridRow: 3, gridCol: 15, shells: [2, 8, 5], electronConfig: '[Ne] 3s² 3p³'),
  PeriodicElement(number: 16, symbol: 'S', name: 'Sulfur', atomicMass: '32.06', category: ElementCategory.nonmetal, block: 'p', period: 3, group: 16, gridRow: 3, gridCol: 16, shells: [2, 8, 6], electronConfig: '[Ne] 3s² 3p⁴'),
  PeriodicElement(number: 17, symbol: 'Cl', name: 'Chlorine', atomicMass: '35.45', category: ElementCategory.halogen, block: 'p', period: 3, group: 17, gridRow: 3, gridCol: 17, shells: [2, 8, 7], electronConfig: '[Ne] 3s² 3p⁵', state: 'Gas'),
  PeriodicElement(number: 18, symbol: 'Ar', name: 'Argon', atomicMass: '39.948', category: ElementCategory.nobleGas, block: 'p', period: 3, group: 18, gridRow: 3, gridCol: 18, shells: [2, 8, 8], electronConfig: '[Ne] 3s² 3p⁶', state: 'Gas'),

  // Period 4
  PeriodicElement(number: 19, symbol: 'K', name: 'Potassium', atomicMass: '39.098', category: ElementCategory.alkaliMetal, block: 's', period: 4, group: 1, gridRow: 4, gridCol: 1, shells: [2, 8, 8, 1], electronConfig: '[Ar] 4s¹'),
  PeriodicElement(number: 20, symbol: 'Ca', name: 'Calcium', atomicMass: '40.078', category: ElementCategory.alkalineEarth, block: 's', period: 4, group: 2, gridRow: 4, gridCol: 2, shells: [2, 8, 8, 2], electronConfig: '[Ar] 4s²'),
  PeriodicElement(number: 21, symbol: 'Sc', name: 'Scandium', atomicMass: '44.956', category: ElementCategory.transitionMetal, block: 'd', period: 4, group: 3, gridRow: 4, gridCol: 3, shells: [2, 8, 9, 2], electronConfig: '[Ar] 3d¹ 4s²'),
  PeriodicElement(number: 22, symbol: 'Ti', name: 'Titanium', atomicMass: '47.867', category: ElementCategory.transitionMetal, block: 'd', period: 4, group: 4, gridRow: 4, gridCol: 4, shells: [2, 8, 10, 2], electronConfig: '[Ar] 3d² 4s²'),
  PeriodicElement(number: 23, symbol: 'V', name: 'Vanadium', atomicMass: '50.942', category: ElementCategory.transitionMetal, block: 'd', period: 4, group: 5, gridRow: 4, gridCol: 5, shells: [2, 8, 11, 2], electronConfig: '[Ar] 3d³ 4s²'),
  PeriodicElement(number: 24, symbol: 'Cr', name: 'Chromium', atomicMass: '51.996', category: ElementCategory.transitionMetal, block: 'd', period: 4, group: 6, gridRow: 4, gridCol: 6, shells: [2, 8, 13, 1], electronConfig: '[Ar] 3d⁵ 4s¹'),
  PeriodicElement(number: 25, symbol: 'Mn', name: 'Manganese', atomicMass: '54.938', category: ElementCategory.transitionMetal, block: 'd', period: 4, group: 7, gridRow: 4, gridCol: 7, shells: [2, 8, 13, 2], electronConfig: '[Ar] 3d⁵ 4s²'),
  PeriodicElement(number: 26, symbol: 'Fe', name: 'Iron', atomicMass: '55.845', category: ElementCategory.transitionMetal, block: 'd', period: 4, group: 8, gridRow: 4, gridCol: 8, shells: [2, 8, 14, 2], electronConfig: '[Ar] 3d⁶ 4s²'),
  PeriodicElement(number: 27, symbol: 'Co', name: 'Cobalt', atomicMass: '58.933', category: ElementCategory.transitionMetal, block: 'd', period: 4, group: 9, gridRow: 4, gridCol: 9, shells: [2, 8, 15, 2], electronConfig: '[Ar] 3d⁷ 4s²'),
  PeriodicElement(number: 28, symbol: 'Ni', name: 'Nickel', atomicMass: '58.693', category: ElementCategory.transitionMetal, block: 'd', period: 4, group: 10, gridRow: 4, gridCol: 10, shells: [2, 8, 16, 2], electronConfig: '[Ar] 3d⁸ 4s²'),
  PeriodicElement(number: 29, symbol: 'Cu', name: 'Copper', atomicMass: '63.546', category: ElementCategory.transitionMetal, block: 'd', period: 4, group: 11, gridRow: 4, gridCol: 11, shells: [2, 8, 18, 1], electronConfig: '[Ar] 3d¹⁰ 4s¹'),
  PeriodicElement(number: 30, symbol: 'Zn', name: 'Zinc', atomicMass: '65.38', category: ElementCategory.transitionMetal, block: 'd', period: 4, group: 12, gridRow: 4, gridCol: 12, shells: [2, 8, 18, 2], electronConfig: '[Ar] 3d¹⁰ 4s²'),
  PeriodicElement(number: 31, symbol: 'Ga', name: 'Gallium', atomicMass: '69.723', category: ElementCategory.postTransition, block: 'p', period: 4, group: 13, gridRow: 4, gridCol: 13, shells: [2, 8, 18, 3], electronConfig: '[Ar] 3d¹⁰ 4s² 4p¹'),
  PeriodicElement(number: 32, symbol: 'Ge', name: 'Germanium', atomicMass: '72.630', category: ElementCategory.metalloid, block: 'p', period: 4, group: 14, gridRow: 4, gridCol: 14, shells: [2, 8, 18, 4], electronConfig: '[Ar] 3d¹⁰ 4s² 4p²'),
  PeriodicElement(number: 33, symbol: 'As', name: 'Arsenic', atomicMass: '74.922', category: ElementCategory.metalloid, block: 'p', period: 4, group: 15, gridRow: 4, gridCol: 15, shells: [2, 8, 18, 5], electronConfig: '[Ar] 3d¹⁰ 4s² 4p³'),
  PeriodicElement(number: 34, symbol: 'Se', name: 'Selenium', atomicMass: '78.971', category: ElementCategory.nonmetal, block: 'p', period: 4, group: 16, gridRow: 4, gridCol: 16, shells: [2, 8, 18, 6], electronConfig: '[Ar] 3d¹⁰ 4s² 4p⁴'),
  PeriodicElement(number: 35, symbol: 'Br', name: 'Bromine', atomicMass: '79.904', category: ElementCategory.halogen, block: 'p', period: 4, group: 17, gridRow: 4, gridCol: 17, shells: [2, 8, 18, 7], electronConfig: '[Ar] 3d¹⁰ 4s² 4p⁵', state: 'Liquid'),
  PeriodicElement(number: 36, symbol: 'Kr', name: 'Krypton', atomicMass: '83.798', category: ElementCategory.nobleGas, block: 'p', period: 4, group: 18, gridRow: 4, gridCol: 18, shells: [2, 8, 18, 8], electronConfig: '[Ar] 3d¹⁰ 4s² 4p⁶', state: 'Gas'),

  // Period 5
  PeriodicElement(number: 37, symbol: 'Rb', name: 'Rubidium', atomicMass: '85.468', category: ElementCategory.alkaliMetal, block: 's', period: 5, group: 1, gridRow: 5, gridCol: 1, shells: [2, 8, 18, 8, 1], electronConfig: '[Kr] 5s¹'),
  PeriodicElement(number: 38, symbol: 'Sr', name: 'Strontium', atomicMass: '87.62', category: ElementCategory.alkalineEarth, block: 's', period: 5, group: 2, gridRow: 5, gridCol: 2, shells: [2, 8, 18, 8, 2], electronConfig: '[Kr] 5s²'),
  PeriodicElement(number: 39, symbol: 'Y', name: 'Yttrium', atomicMass: '88.906', category: ElementCategory.transitionMetal, block: 'd', period: 5, group: 3, gridRow: 5, gridCol: 3, shells: [2, 8, 18, 9, 2], electronConfig: '[Kr] 4d¹ 5s²'),
  PeriodicElement(number: 40, symbol: 'Zr', name: 'Zirconium', atomicMass: '91.224', category: ElementCategory.transitionMetal, block: 'd', period: 5, group: 4, gridRow: 5, gridCol: 4, shells: [2, 8, 18, 10, 2], electronConfig: '[Kr] 4d² 5s²'),
  PeriodicElement(number: 41, symbol: 'Nb', name: 'Niobium', atomicMass: '92.906', category: ElementCategory.transitionMetal, block: 'd', period: 5, group: 5, gridRow: 5, gridCol: 5, shells: [2, 8, 18, 12, 1], electronConfig: '[Kr] 4d⁴ 5s¹'),
  PeriodicElement(number: 42, symbol: 'Mo', name: 'Molybdenum', atomicMass: '95.95', category: ElementCategory.transitionMetal, block: 'd', period: 5, group: 6, gridRow: 5, gridCol: 6, shells: [2, 8, 18, 13, 1], electronConfig: '[Kr] 4d⁵ 5s¹'),
  PeriodicElement(number: 43, symbol: 'Tc', name: 'Technetium', atomicMass: '[98]', category: ElementCategory.transitionMetal, block: 'd', period: 5, group: 7, gridRow: 5, gridCol: 7, shells: [2, 8, 18, 13, 2], electronConfig: '[Kr] 4d⁵ 5s²'),
  PeriodicElement(number: 44, symbol: 'Ru', name: 'Ruthenium', atomicMass: '101.07', category: ElementCategory.transitionMetal, block: 'd', period: 5, group: 8, gridRow: 5, gridCol: 8, shells: [2, 8, 18, 15, 1], electronConfig: '[Kr] 4d⁷ 5s¹'),
  PeriodicElement(number: 45, symbol: 'Rh', name: 'Rhodium', atomicMass: '102.91', category: ElementCategory.transitionMetal, block: 'd', period: 5, group: 9, gridRow: 5, gridCol: 9, shells: [2, 8, 18, 16, 1], electronConfig: '[Kr] 4d⁸ 5s¹'),
  PeriodicElement(number: 46, symbol: 'Pd', name: 'Palladium', atomicMass: '106.42', category: ElementCategory.transitionMetal, block: 'd', period: 5, group: 10, gridRow: 5, gridCol: 10, shells: [2, 8, 18, 18], electronConfig: '[Kr] 4d¹⁰'),
  PeriodicElement(number: 47, symbol: 'Ag', name: 'Silver', atomicMass: '107.87', category: ElementCategory.transitionMetal, block: 'd', period: 5, group: 11, gridRow: 5, gridCol: 11, shells: [2, 8, 18, 18, 1], electronConfig: '[Kr] 4d¹⁰ 5s¹'),
  PeriodicElement(number: 48, symbol: 'Cd', name: 'Cadmium', atomicMass: '112.41', category: ElementCategory.transitionMetal, block: 'd', period: 5, group: 12, gridRow: 5, gridCol: 12, shells: [2, 8, 18, 18, 2], electronConfig: '[Kr] 4d¹⁰ 5s²'),
  PeriodicElement(number: 49, symbol: 'In', name: 'Indium', atomicMass: '114.82', category: ElementCategory.postTransition, block: 'p', period: 5, group: 13, gridRow: 5, gridCol: 13, shells: [2, 8, 18, 18, 3], electronConfig: '[Kr] 4d¹⁰ 5s² 5p¹'),
  PeriodicElement(number: 50, symbol: 'Sn', name: 'Tin', atomicMass: '118.71', category: ElementCategory.postTransition, block: 'p', period: 5, group: 14, gridRow: 5, gridCol: 14, shells: [2, 8, 18, 18, 4], electronConfig: '[Kr] 4d¹⁰ 5s² 5p²'),
  PeriodicElement(number: 51, symbol: 'Sb', name: 'Antimony', atomicMass: '121.76', category: ElementCategory.metalloid, block: 'p', period: 5, group: 15, gridRow: 5, gridCol: 15, shells: [2, 8, 18, 18, 5], electronConfig: '[Kr] 4d¹⁰ 5s² 5p³'),
  PeriodicElement(number: 52, symbol: 'Te', name: 'Tellurium', atomicMass: '127.60', category: ElementCategory.metalloid, block: 'p', period: 5, group: 16, gridRow: 5, gridCol: 16, shells: [2, 8, 18, 18, 6], electronConfig: '[Kr] 4d¹⁰ 5s² 5p⁴'),
  PeriodicElement(number: 53, symbol: 'I', name: 'Iodine', atomicMass: '126.90', category: ElementCategory.halogen, block: 'p', period: 5, group: 17, gridRow: 5, gridCol: 17, shells: [2, 8, 18, 18, 7], electronConfig: '[Kr] 4d¹⁰ 5s² 5p⁵'),
  PeriodicElement(number: 54, symbol: 'Xe', name: 'Xenon', atomicMass: '131.29', category: ElementCategory.nobleGas, block: 'p', period: 5, group: 18, gridRow: 5, gridCol: 18, shells: [2, 8, 18, 18, 8], electronConfig: '[Kr] 4d¹⁰ 5s² 5p⁶', state: 'Gas'),

  // Period 6 (Main + Transition)
  PeriodicElement(number: 55, symbol: 'Cs', name: 'Caesium', atomicMass: '132.91', category: ElementCategory.alkaliMetal, block: 's', period: 6, group: 1, gridRow: 6, gridCol: 1, shells: [2, 8, 18, 18, 8, 1], electronConfig: '[Xe] 6s¹'),
  PeriodicElement(number: 56, symbol: 'Ba', name: 'Barium', atomicMass: '137.33', category: ElementCategory.alkalineEarth, block: 's', period: 6, group: 2, gridRow: 6, gridCol: 2, shells: [2, 8, 18, 18, 8, 2], electronConfig: '[Xe] 6s²'),
  // 57-71 Lanthanides below in gridRow 8 (f-block)
  PeriodicElement(number: 72, symbol: 'Hf', name: 'Hafnium', atomicMass: '178.49', category: ElementCategory.transitionMetal, block: 'd', period: 6, group: 4, gridRow: 6, gridCol: 4, shells: [2, 8, 18, 32, 10, 2], electronConfig: '[Xe] 4f¹⁴ 5d² 6s²'),
  PeriodicElement(number: 73, symbol: 'Ta', name: 'Tantalum', atomicMass: '180.95', category: ElementCategory.transitionMetal, block: 'd', period: 6, group: 5, gridRow: 6, gridCol: 5, shells: [2, 8, 18, 32, 11, 2], electronConfig: '[Xe] 4f¹⁴ 5d³ 6s²'),
  PeriodicElement(number: 74, symbol: 'W', name: 'Tungsten', atomicMass: '183.84', category: ElementCategory.transitionMetal, block: 'd', period: 6, group: 6, gridRow: 6, gridCol: 6, shells: [2, 8, 18, 32, 12, 2], electronConfig: '[Xe] 4f¹⁴ 5d⁴ 6s²'),
  PeriodicElement(number: 75, symbol: 'Re', name: 'Rhenium', atomicMass: '186.21', category: ElementCategory.transitionMetal, block: 'd', period: 6, group: 7, gridRow: 6, gridCol: 7, shells: [2, 8, 18, 32, 13, 2], electronConfig: '[Xe] 4f¹⁴ 5d⁵ 6s²'),
  PeriodicElement(number: 76, symbol: 'Os', name: 'Osmium', atomicMass: '190.23', category: ElementCategory.transitionMetal, block: 'd', period: 6, group: 8, gridRow: 6, gridCol: 8, shells: [2, 8, 18, 32, 14, 2], electronConfig: '[Xe] 4f¹⁴ 5d⁶ 6s²'),
  PeriodicElement(number: 77, symbol: 'Ir', name: 'Iridium', atomicMass: '192.22', category: ElementCategory.transitionMetal, block: 'd', period: 6, group: 9, gridRow: 6, gridCol: 9, shells: [2, 8, 18, 32, 15, 2], electronConfig: '[Xe] 4f¹⁴ 5d⁷ 6s²'),
  PeriodicElement(number: 78, symbol: 'Pt', name: 'Platinum', atomicMass: '195.08', category: ElementCategory.transitionMetal, block: 'd', period: 6, group: 10, gridRow: 6, gridCol: 10, shells: [2, 8, 18, 32, 17, 1], electronConfig: '[Xe] 4f¹⁴ 5d⁹ 6s¹'),
  PeriodicElement(number: 79, symbol: 'Au', name: 'Gold', atomicMass: '196.97', category: ElementCategory.transitionMetal, block: 'd', period: 6, group: 11, gridRow: 6, gridCol: 11, shells: [2, 8, 18, 32, 18, 1], electronConfig: '[Xe] 4f¹⁴ 5d¹⁰ 6s¹'),
  PeriodicElement(number: 80, symbol: 'Hg', name: 'Mercury', atomicMass: '200.59', category: ElementCategory.transitionMetal, block: 'd', period: 6, group: 12, gridRow: 6, gridCol: 12, shells: [2, 8, 18, 32, 18, 2], electronConfig: '[Xe] 4f¹⁴ 5d¹⁰ 6s²', state: 'Liquid'),
  PeriodicElement(number: 81, symbol: 'Tl', name: 'Thallium', atomicMass: '204.38', category: ElementCategory.postTransition, block: 'p', period: 6, group: 13, gridRow: 6, gridCol: 13, shells: [2, 8, 18, 32, 18, 3], electronConfig: '[Xe] 4f¹⁴ 5d¹⁰ 6s² 6p¹'),
  PeriodicElement(number: 82, symbol: 'Pb', name: 'Lead', atomicMass: '207.2', category: ElementCategory.postTransition, block: 'p', period: 6, group: 14, gridRow: 6, gridCol: 14, shells: [2, 8, 18, 32, 18, 4], electronConfig: '[Xe] 4f¹⁴ 5d¹⁰ 6s² 6p²'),
  PeriodicElement(number: 83, symbol: 'Bi', name: 'Bismuth', atomicMass: '208.98', category: ElementCategory.postTransition, block: 'p', period: 6, group: 15, gridRow: 6, gridCol: 15, shells: [2, 8, 18, 32, 18, 5], electronConfig: '[Xe] 4f¹⁴ 5d¹⁰ 6s² 6p³'),
  PeriodicElement(number: 84, symbol: 'Po', name: 'Polonium', atomicMass: '[209]', category: ElementCategory.postTransition, block: 'p', period: 6, group: 16, gridRow: 6, gridCol: 16, shells: [2, 8, 18, 32, 18, 6], electronConfig: '[Xe] 4f¹⁴ 5d¹⁰ 6s² 6p⁴'),
  PeriodicElement(number: 85, symbol: 'At', name: 'Astatine', atomicMass: '[210]', category: ElementCategory.halogen, block: 'p', period: 6, group: 17, gridRow: 6, gridCol: 17, shells: [2, 8, 18, 32, 18, 7], electronConfig: '[Xe] 4f¹⁴ 5d¹⁰ 6s² 6p⁵'),
  PeriodicElement(number: 86, symbol: 'Rn', name: 'Radon', atomicMass: '[222]', category: ElementCategory.nobleGas, block: 'p', period: 6, group: 18, gridRow: 6, gridCol: 18, shells: [2, 8, 18, 32, 18, 8], electronConfig: '[Xe] 4f¹⁴ 5d¹⁰ 6s² 6p⁶', state: 'Gas'),

  // Period 7 (Main + Transition)
  PeriodicElement(number: 87, symbol: 'Fr', name: 'Francium', atomicMass: '[223]', category: ElementCategory.alkaliMetal, block: 's', period: 7, group: 1, gridRow: 7, gridCol: 1, shells: [2, 8, 18, 32, 18, 8, 1], electronConfig: '[Rn] 7s¹'),
  PeriodicElement(number: 88, symbol: 'Ra', name: 'Radium', atomicMass: '[226]', category: ElementCategory.alkalineEarth, block: 's', period: 7, group: 2, gridRow: 7, gridCol: 2, shells: [2, 8, 18, 32, 18, 8, 2], electronConfig: '[Rn] 7s²'),
  // 89-103 Actinides below in gridRow 9 (f-block)
  PeriodicElement(number: 104, symbol: 'Rf', name: 'Rutherfordium', atomicMass: '[267]', category: ElementCategory.transitionMetal, block: 'd', period: 7, group: 4, gridRow: 7, gridCol: 4, shells: [2, 8, 18, 32, 32, 10, 2], electronConfig: '[Rn] 5f¹⁴ 6d² 7s²'),
  PeriodicElement(number: 105, symbol: 'Db', name: 'Dubnium', atomicMass: '[268]', category: ElementCategory.transitionMetal, block: 'd', period: 7, group: 5, gridRow: 7, gridCol: 5, shells: [2, 8, 18, 32, 32, 11, 2], electronConfig: '[Rn] 5f¹⁴ 6d³ 7s²'),
  PeriodicElement(number: 106, symbol: 'Sg', name: 'Seaborgium', atomicMass: '[269]', category: ElementCategory.transitionMetal, block: 'd', period: 7, group: 6, gridRow: 7, gridCol: 6, shells: [2, 8, 18, 32, 32, 12, 2], electronConfig: '[Rn] 5f¹⁴ 6d⁴ 7s²'),
  PeriodicElement(number: 107, symbol: 'Bh', name: 'Bohrium', atomicMass: '[270]', category: ElementCategory.transitionMetal, block: 'd', period: 7, group: 7, gridRow: 7, gridCol: 7, shells: [2, 8, 18, 32, 32, 13, 2], electronConfig: '[Rn] 5f¹⁴ 6d⁵ 7s²'),
  PeriodicElement(number: 108, symbol: 'Hs', name: 'Hassium', atomicMass: '[277]', category: ElementCategory.transitionMetal, block: 'd', period: 7, group: 8, gridRow: 7, gridCol: 8, shells: [2, 8, 18, 32, 32, 14, 2], electronConfig: '[Rn] 5f¹⁴ 6d⁶ 7s²'),
  PeriodicElement(number: 109, symbol: 'Mt', name: 'Meitnerium', atomicMass: '[278]', category: ElementCategory.unknown, block: 'd', period: 7, group: 9, gridRow: 7, gridCol: 9, shells: [2, 8, 18, 32, 32, 15, 2], electronConfig: '[Rn] 5f¹⁴ 6d⁷ 7s²'),
  PeriodicElement(number: 110, symbol: 'Ds', name: 'Darmstadtium', atomicMass: '[281]', category: ElementCategory.unknown, block: 'd', period: 7, group: 10, gridRow: 7, gridCol: 10, shells: [2, 8, 18, 32, 32, 17, 1], electronConfig: '[Rn] 5f¹⁴ 6d⁹ 7s¹'),
  PeriodicElement(number: 111, symbol: 'Rg', name: 'Roentgenium', atomicMass: '[282]', category: ElementCategory.unknown, block: 'd', period: 7, group: 11, gridRow: 7, gridCol: 11, shells: [2, 8, 18, 32, 32, 18, 1], electronConfig: '[Rn] 5f¹⁴ 6d¹⁰ 7s¹'),
  PeriodicElement(number: 112, symbol: 'Cn', name: 'Copernicium', atomicMass: '[285]', category: ElementCategory.transitionMetal, block: 'd', period: 7, group: 12, gridRow: 7, gridCol: 12, shells: [2, 8, 18, 32, 32, 18, 2], electronConfig: '[Rn] 5f¹⁴ 6d¹⁰ 7s²'),
  PeriodicElement(number: 113, symbol: 'Nh', name: 'Nihonium', atomicMass: '[286]', category: ElementCategory.unknown, block: 'p', period: 7, group: 13, gridRow: 7, gridCol: 13, shells: [2, 8, 18, 32, 32, 18, 3], electronConfig: '[Rn] 5f¹⁴ 6d¹⁰ 7s² 7p¹'),
  PeriodicElement(number: 114, symbol: 'Fl', name: 'Flerovium', atomicMass: '[289]', category: ElementCategory.unknown, block: 'p', period: 7, group: 14, gridRow: 7, gridCol: 14, shells: [2, 8, 18, 32, 32, 18, 4], electronConfig: '[Rn] 5f¹⁴ 6d¹⁰ 7s² 7p²'),
  PeriodicElement(number: 115, symbol: 'Mc', name: 'Moscovium', atomicMass: '[290]', category: ElementCategory.unknown, block: 'p', period: 7, group: 15, gridRow: 7, gridCol: 15, shells: [2, 8, 18, 32, 32, 18, 5], electronConfig: '[Rn] 5f¹⁴ 6d¹⁰ 7s² 7p³'),
  PeriodicElement(number: 116, symbol: 'Lv', name: 'Livermorium', atomicMass: '[293]', category: ElementCategory.unknown, block: 'p', period: 7, group: 16, gridRow: 7, gridCol: 16, shells: [2, 8, 18, 32, 32, 18, 6], electronConfig: '[Rn] 5f¹⁴ 6d¹⁰ 7s² 7p⁴'),
  PeriodicElement(number: 117, symbol: 'Ts', name: 'Tennessine', atomicMass: '[294]', category: ElementCategory.unknown, block: 'p', period: 7, group: 17, gridRow: 7, gridCol: 17, shells: [2, 8, 18, 32, 32, 18, 7], electronConfig: '[Rn] 5f¹⁴ 6d¹⁰ 7s² 7p⁵'),
  PeriodicElement(number: 118, symbol: 'Og', name: 'Oganesson', atomicMass: '[294]', category: ElementCategory.unknown, block: 'p', period: 7, group: 18, gridRow: 7, gridCol: 18, shells: [2, 8, 18, 32, 32, 18, 8], electronConfig: '[Rn] 5f¹⁴ 6d¹⁰ 7s² 7p⁶'),

  // Lanthanides (57-71, Period 6, f-block row 8 cols 4..18)
  PeriodicElement(number: 57, symbol: 'La', name: 'Lanthanum', atomicMass: '138.91', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 4, shells: [2, 8, 18, 18, 9, 2], electronConfig: '[Xe] 5d¹ 6s²'),
  PeriodicElement(number: 58, symbol: 'Ce', name: 'Cerium', atomicMass: '140.12', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 5, shells: [2, 8, 18, 19, 9, 2], electronConfig: '[Xe] 4f¹ 5d¹ 6s²'),
  PeriodicElement(number: 59, symbol: 'Pr', name: 'Praseodymium', atomicMass: '140.91', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 6, shells: [2, 8, 18, 21, 8, 2], electronConfig: '[Xe] 4f³ 6s²'),
  PeriodicElement(number: 60, symbol: 'Nd', name: 'Neodymium', atomicMass: '144.24', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 7, shells: [2, 8, 18, 22, 8, 2], electronConfig: '[Xe] 4f⁴ 6s²'),
  PeriodicElement(number: 61, symbol: 'Pm', name: 'Promethium', atomicMass: '[145]', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 8, shells: [2, 8, 18, 23, 8, 2], electronConfig: '[Xe] 4f⁵ 6s²'),
  PeriodicElement(number: 62, symbol: 'Sm', name: 'Samarium', atomicMass: '150.36', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 9, shells: [2, 8, 18, 24, 8, 2], electronConfig: '[Xe] 4f⁶ 6s²'),
  PeriodicElement(number: 63, symbol: 'Eu', name: 'Europium', atomicMass: '151.96', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 10, shells: [2, 8, 18, 25, 8, 2], electronConfig: '[Xe] 4f⁷ 6s²'),
  PeriodicElement(number: 64, symbol: 'Gd', name: 'Gadolinium', atomicMass: '157.25', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 11, shells: [2, 8, 18, 25, 9, 2], electronConfig: '[Xe] 4f⁷ 5d¹ 6s²'),
  PeriodicElement(number: 65, symbol: 'Tb', name: 'Terbium', atomicMass: '158.93', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 12, shells: [2, 8, 18, 27, 8, 2], electronConfig: '[Xe] 4f⁹ 6s²'),
  PeriodicElement(number: 66, symbol: 'Dy', name: 'Dysprosium', atomicMass: '162.50', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 13, shells: [2, 8, 18, 28, 8, 2], electronConfig: '[Xe] 4f¹⁰ 6s²'),
  PeriodicElement(number: 67, symbol: 'Ho', name: 'Holmium', atomicMass: '164.93', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 14, shells: [2, 8, 18, 29, 8, 2], electronConfig: '[Xe] 4f¹¹ 6s²'),
  PeriodicElement(number: 68, symbol: 'Er', name: 'Erbium', atomicMass: '167.26', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 15, shells: [2, 8, 18, 30, 8, 2], electronConfig: '[Xe] 4f¹² 6s²'),
  PeriodicElement(number: 69, symbol: 'Tm', name: 'Thulium', atomicMass: '168.93', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 16, shells: [2, 8, 18, 31, 8, 2], electronConfig: '[Xe] 4f¹³ 6s²'),
  PeriodicElement(number: 70, symbol: 'Yb', name: 'Ytterbium', atomicMass: '173.05', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 17, shells: [2, 8, 18, 32, 8, 2], electronConfig: '[Xe] 4f¹⁴ 6s²'),
  PeriodicElement(number: 71, symbol: 'Lu', name: 'Lutetium', atomicMass: '174.97', category: ElementCategory.lanthanide, block: 'f', period: 6, group: 3, gridRow: 8, gridCol: 18, shells: [2, 8, 18, 32, 9, 2], electronConfig: '[Xe] 4f¹⁴ 5d¹ 6s²'),

  // Actinides (89-103, Period 7, f-block row 9 cols 4..18)
  PeriodicElement(number: 89, symbol: 'Ac', name: 'Actinium', atomicMass: '[227]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 4, shells: [2, 8, 18, 32, 18, 9, 2], electronConfig: '[Rn] 6d¹ 7s²'),
  PeriodicElement(number: 90, symbol: 'Th', name: 'Thorium', atomicMass: '232.04', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 5, shells: [2, 8, 18, 32, 18, 10, 2], electronConfig: '[Rn] 6d² 7s²'),
  PeriodicElement(number: 91, symbol: 'Pa', name: 'Protactinium', atomicMass: '231.04', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 6, shells: [2, 8, 18, 32, 20, 9, 2], electronConfig: '[Rn] 5f² 6d¹ 7s²'),
  PeriodicElement(number: 92, symbol: 'U', name: 'Uranium', atomicMass: '238.03', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 7, shells: [2, 8, 18, 32, 21, 9, 2], electronConfig: '[Rn] 5f³ 6d¹ 7s²'),
  PeriodicElement(number: 93, symbol: 'Np', name: 'Neptunium', atomicMass: '[237]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 8, shells: [2, 8, 18, 32, 22, 9, 2], electronConfig: '[Rn] 5f⁴ 6d¹ 7s²'),
  PeriodicElement(number: 94, symbol: 'Pu', name: 'Plutonium', atomicMass: '[244]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 9, shells: [2, 8, 18, 32, 24, 8, 2], electronConfig: '[Rn] 5f⁶ 7s²'),
  PeriodicElement(number: 95, symbol: 'Am', name: 'Americium', atomicMass: '[243]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 10, shells: [2, 8, 18, 32, 25, 8, 2], electronConfig: '[Rn] 5f⁷ 7s²'),
  PeriodicElement(number: 96, symbol: 'Cm', name: 'Curium', atomicMass: '[247]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 11, shells: [2, 8, 18, 32, 25, 9, 2], electronConfig: '[Rn] 5f⁷ 6d¹ 7s²'),
  PeriodicElement(number: 97, symbol: 'Bk', name: 'Berkelium', atomicMass: '[247]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 12, shells: [2, 8, 18, 32, 27, 8, 2], electronConfig: '[Rn] 5f⁹ 7s²'),
  PeriodicElement(number: 98, symbol: 'Cf', name: 'Californium', atomicMass: '[251]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 13, shells: [2, 8, 18, 32, 28, 8, 2], electronConfig: '[Rn] 5f¹⁰ 7s²'),
  PeriodicElement(number: 99, symbol: 'Es', name: 'Einsteinium', atomicMass: '[252]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 14, shells: [2, 8, 18, 32, 29, 8, 2], electronConfig: '[Rn] 5f¹¹ 7s²'),
  PeriodicElement(number: 100, symbol: 'Fm', name: 'Fermium', atomicMass: '[257]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 15, shells: [2, 8, 18, 32, 30, 8, 2], electronConfig: '[Rn] 5f¹² 7s²'),
  PeriodicElement(number: 101, symbol: 'Md', name: 'Mendelevium', atomicMass: '[258]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 16, shells: [2, 8, 18, 32, 31, 8, 2], electronConfig: '[Rn] 5f¹³ 7s²'),
  PeriodicElement(number: 102, symbol: 'No', name: 'Nobelium', atomicMass: '[259]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 17, shells: [2, 8, 18, 32, 32, 8, 2], electronConfig: '[Rn] 5f¹⁴ 7s²'),
  PeriodicElement(number: 103, symbol: 'Lr', name: 'Lawrencium', atomicMass: '[266]', category: ElementCategory.actinide, block: 'f', period: 7, group: 3, gridRow: 9, gridCol: 18, shells: [2, 8, 18, 32, 32, 8, 3], electronConfig: '[Rn] 5f¹⁴ 7s² 7p¹'),
];
