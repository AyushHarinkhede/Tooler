import 'package:flutter/material.dart';

import '../widgets_3d/tooler_svg_icons.dart';
import 'periodic_table_data.dart';

/// A curated property chip paired with a custom vector SVG icon.
class SpecialPropertyItem {
  final String label;
  final SpecialPropertySvgKind icon;

  const SpecialPropertyItem({
    required this.label,
    required this.icon,
  });
}

/// Complete profile for a Special Element or Engineered Functional Alloy shown
/// in the Periodic Table's dedicated Special Elements Hover Page.
class SpecialElementProfile {
  final String id;
  final String name;
  final String symbol;
  final int? atomicNumber;
  final String identityBadge;
  final String importanceIdentity;
  final ElementCategory category;

  /// Characteristic real-world metallic / physical color (plus secondary sheen
  /// for anodized / iridescent metals like Bismuth & Titanium).
  final Color metalColor;
  final Color metalSecondaryColor;
  final String metalColorName;

  final bool isMoreExtra;
  final List<SpecialPropertyItem> properties;
  final String bestPropertyTitle;
  final String bestPropertyDetail;
  final SpecialPropertySvgKind bestPropertyIcon;
  final String keyApplications;

  const SpecialElementProfile({
    required this.id,
    required this.name,
    required this.symbol,
    required this.atomicNumber,
    required this.identityBadge,
    required this.importanceIdentity,
    required this.category,
    required this.metalColor,
    required this.metalSecondaryColor,
    required this.metalColorName,
    required this.isMoreExtra,
    required this.properties,
    required this.bestPropertyTitle,
    required this.bestPropertyDetail,
    required this.bestPropertyIcon,
    required this.keyApplications,
  });
}

/// Curated Special Elements (7 Core + 6 More Metals & Functional Alloys).
const List<SpecialElementProfile> kSpecialElementProfiles = [
  // ---------------------------------------------------------------------------
  // 7 CORE SPECIAL ELEMENTS
  // ---------------------------------------------------------------------------
  SpecialElementProfile(
    id: 'mercury',
    name: 'Mercury',
    symbol: 'Hg',
    atomicNumber: 80,
    identityBadge: '80 Hg • Transition Metal',
    importanceIdentity: 'Only Metallic Element Liquid at Room Temperature',
    category: ElementCategory.transitionMetal,
    metalColor: Color(0xFFA8B5C4),
    metalSecondaryColor: Color(0xFFDCE4EE),
    metalColorName: 'Mirror Liquid Silver',
    isMoreExtra: false,
    properties: [
      SpecialPropertyItem(
        label: 'Liquid Form',
        icon: SpecialPropertySvgKind.liquidDrop,
      ),
      SpecialPropertyItem(
        label: 'Expansion',
        icon: SpecialPropertySvgKind.thermalExpand,
      ),
    ],
    bestPropertyTitle: 'Liquid Metal + Uniform Thermal Expansion',
    bestPropertyDetail:
        'Flows as a dense mirror liquid (13.53 g/cm³) from -38.8 °C and expands smoothly with heat without wetting glass.',
    bestPropertyIcon: SpecialPropertySvgKind.thermalExpand,
    keyApplications:
        'Clinical thermometers, barometers, tilt switches, dental amalgams',
  ),
  SpecialElementProfile(
    id: 'gold',
    name: 'Gold',
    symbol: 'Au',
    atomicNumber: 79,
    identityBadge: '79 Au • Transition Metal',
    importanceIdentity: 'Noble Corrosion-Proof Lustrous Metal',
    category: ElementCategory.transitionMetal,
    metalColor: Color(0xFFE5A919),
    metalSecondaryColor: Color(0xFFFDE047),
    metalColorName: 'Rich Metallic Gold',
    isMoreExtra: false,
    properties: [
      SpecialPropertyItem(
        label: 'Non Rust',
        icon: SpecialPropertySvgKind.rustShield,
      ),
      SpecialPropertyItem(
        label: 'Bad Conductor of Air and Water',
        icon: SpecialPropertySvgKind.airWaterBarrier,
      ),
    ],
    bestPropertyTitle: 'Zero Rust + Air & Water Barrier',
    bestPropertyDetail:
        'Never rusts or tarnishes and forms a chemically impervious surface against air, moisture, and humidity over centuries.',
    bestPropertyIcon: SpecialPropertySvgKind.rustShield,
    keyApplications:
        'Precision circuit contacts, aerospace thermal shields, jewellery, bullion',
  ),
  SpecialElementProfile(
    id: 'lithium',
    name: 'Lithium',
    symbol: 'Li',
    atomicNumber: 3,
    identityBadge: '3 Li • Alkali Metal',
    importanceIdentity: 'Lightest Solid Metal & Modern Ion Carrier',
    category: ElementCategory.alkaliMetal,
    metalColor: Color(0xFF94A3B8),
    metalSecondaryColor: Color(0xFFE2E8F0),
    metalColorName: 'Pale Silvery White',
    isMoreExtra: false,
    properties: [
      SpecialPropertyItem(
        label: 'Lightweight',
        icon: SpecialPropertySvgKind.featherLight,
      ),
      SpecialPropertyItem(
        label: 'Holds Electricity Ions',
        icon: SpecialPropertySvgKind.ionBattery,
      ),
    ],
    bestPropertyTitle: 'Ultra-Light Metal + High Energy Ion Storage',
    bestPropertyDetail:
        'Half the density of water (0.53 g/cm³) with unmatched electrochemical potential for storing and shuttling Li⁺ charge ions.',
    bestPropertyIcon: SpecialPropertySvgKind.ionBattery,
    keyApplications:
        'EV & smartphone Li-ion batteries, aerospace Al-Li alloys, grid storage',
  ),
  SpecialElementProfile(
    id: 'bismuth',
    name: 'Bismuth',
    symbol: 'Bi',
    atomicNumber: 83,
    identityBadge: '83 Bi • Post-transition Metal',
    importanceIdentity: 'Low-Conductivity Diamagnetic Crystal Metal',
    category: ElementCategory.postTransition,
    metalColor: Color(0xFF9333EA),
    metalSecondaryColor: Color(0xFF38BDF8),
    metalColorName: 'Iridescent Violet-Silver',
    isMoreExtra: false,
    properties: [
      SpecialPropertyItem(
        label: 'Bad Conductor of Electricity',
        icon: SpecialPropertySvgKind.resistorBlocked,
      ),
    ],
    bestPropertyTitle: 'Poor Electrical Conductor + Strong Diamagnetism',
    bestPropertyDetail:
        'Among the lowest electrical and thermal conductivity of any metal, expands on freezing, and strongly repels magnets.',
    bestPropertyIcon: SpecialPropertySvgKind.resistorBlocked,
    keyApplications:
        'Fire sprinkler fusible alloys, iridescent crystals, non-toxic solder, stomach remedies',
  ),
  SpecialElementProfile(
    id: 'tungsten',
    name: 'Tungsten',
    symbol: 'W',
    atomicNumber: 74,
    identityBadge: '74 W • Transition Metal',
    importanceIdentity: 'Highest Melting-Point Refractory Metal',
    category: ElementCategory.transitionMetal,
    metalColor: Color(0xFF64748B),
    metalSecondaryColor: Color(0xFF9CA3AF),
    metalColorName: 'Gunmetal Steel Grey',
    isMoreExtra: false,
    properties: [
      SpecialPropertyItem(
        label: 'High Tensile',
        icon: SpecialPropertySvgKind.tensileTough,
      ),
      SpecialPropertyItem(
        label: 'Thermals Strong',
        icon: SpecialPropertySvgKind.thermalFlame,
      ),
      SpecialPropertyItem(
        label: 'Scratch Proof',
        icon: SpecialPropertySvgKind.rustShield,
      ),
    ],
    bestPropertyTitle: 'Extreme Heat Strength (3422 °C) + High Tensile',
    bestPropertyDetail:
        'Highest melting point of all pure metals (3422 °C) paired with exceptional tensile strength and diamond-like carbide hardness.',
    bestPropertyIcon: SpecialPropertySvgKind.thermalFlame,
    keyApplications:
        'Rocket nozzles, tungsten carbide rings & drills, TIG electrodes, X-ray targets',
  ),
  SpecialElementProfile(
    id: 'titanium',
    name: 'Titanium',
    symbol: 'Ti',
    atomicNumber: 22,
    identityBadge: '22 Ti • Transition Metal',
    importanceIdentity: 'Non-Magnetic Aerospace Wonder Metal',
    category: ElementCategory.transitionMetal,
    metalColor: Color(0xFF6366F1),
    metalSecondaryColor: Color(0xFF94A3B8),
    metalColorName: 'Anodized Slate & Spectrum',
    isMoreExtra: false,
    properties: [
      SpecialPropertyItem(
        label: 'Low Magnetic Permeability',
        icon: SpecialPropertySvgKind.magnetOff,
      ),
      SpecialPropertyItem(
        label: 'Non Break',
        icon: SpecialPropertySvgKind.tensileTough,
      ),
      SpecialPropertyItem(
        label: 'Colour Change',
        icon: SpecialPropertySvgKind.anodizePrism,
      ),
    ],
    bestPropertyTitle: 'Unbreakable Strength + Voltage Colour Anodizing',
    bestPropertyDetail:
        'Non-magnetic and steel-strong at 45% less weight; varying voltage grows transparent oxide layers that shift across rainbow colours with zero paint.',
    bestPropertyIcon: SpecialPropertySvgKind.anodizePrism,
    keyApplications:
        'Jet airframes, MRI-safe surgical implants, anodized watches, deep-sea hulls',
  ),
  SpecialElementProfile(
    id: 'radium',
    name: 'Radium',
    symbol: 'Ra',
    atomicNumber: 88,
    identityBadge: '88 Ra • Alkaline Earth Metal',
    importanceIdentity: 'Intensely Radioactive Luminescent Element',
    category: ElementCategory.alkalineEarth,
    metalColor: Color(0xFF10B981),
    metalSecondaryColor: Color(0xFF6EE7B7),
    metalColorName: 'Luminous Radium Green',
    isMoreExtra: false,
    properties: [
      SpecialPropertyItem(
        label: 'Glow',
        icon: SpecialPropertySvgKind.radiationGlow,
      ),
      SpecialPropertyItem(
        label: 'Carry Radiation',
        icon: SpecialPropertySvgKind.radiationGlow,
      ),
    ],
    bestPropertyTitle: 'Radioluminescent Glow + Intense Alpha Decay',
    bestPropertyDetail:
        'Fresh silvery metal emits intense alpha & gamma radiation that ionizes surrounding air and excites phosphors into an eerie sustained glow.',
    bestPropertyIcon: SpecialPropertySvgKind.radiationGlow,
    keyApplications:
        'Targeted cancer radiotherapy (Ra-223), historic luminous watch dials, nuclear research',
  ),

  // ---------------------------------------------------------------------------
  // 6 MORE: EXTRA SPECIAL ELEMENTS & SMART ALLOYS
  // ---------------------------------------------------------------------------
  SpecialElementProfile(
    id: 'nitinol',
    name: 'Nitinol',
    symbol: 'NiTi',
    atomicNumber: null,
    identityBadge: 'Ni–Ti Engineered Alloy',
    importanceIdentity: 'Shape-Memory & Superelastic Smart Metal',
    category: ElementCategory.transitionMetal,
    metalColor: Color(0xFF788596),
    metalSecondaryColor: Color(0xFFC7D2FE),
    metalColorName: 'Brushed Nickel-Titanium',
    isMoreExtra: true,
    properties: [
      SpecialPropertyItem(
        label: 'Shape Memory Recall',
        icon: SpecialPropertySvgKind.shapeMemory,
      ),
      SpecialPropertyItem(
        label: 'Superelastic Flex',
        icon: SpecialPropertySvgKind.tensileTough,
      ),
    ],
    bestPropertyTitle: 'Snaps Back to Original Shape When Warmed',
    bestPropertyDetail:
        'Twist or crush it cold and warm water instantly snaps it back to its programmed shape; flexes 10× further than spring steel without permanent kink.',
    bestPropertyIcon: SpecialPropertySvgKind.shapeMemory,
    keyApplications:
        'Self-expanding heart stents, orthodontic wires, indestructible glasses, micro-actuators',
  ),
  SpecialElementProfile(
    id: 'terfenol',
    name: 'Terfenol-D',
    symbol: 'TbDyFe',
    atomicNumber: null,
    identityBadge: 'Tb–Dy–Fe Rare-Earth Alloy',
    importanceIdentity: 'Giant Magnetostrictive Acoustic & Force Alloy',
    category: ElementCategory.lanthanide,
    metalColor: Color(0xFFEC4899),
    metalSecondaryColor: Color(0xFF94A3B8),
    metalColorName: 'Rare-Earth Dark Silver',
    isMoreExtra: true,
    properties: [
      SpecialPropertyItem(
        label: 'Magnetic Shape Pulse',
        icon: SpecialPropertySvgKind.magnetWave,
      ),
      SpecialPropertyItem(
        label: 'High-Force Sound Drive',
        icon: SpecialPropertySvgKind.thermalExpand,
      ),
    ],
    bestPropertyTitle: 'Converts Magnetic Pulses Into Powerful Motion',
    bestPropertyDetail:
        'Holds the highest room-temperature magnetostriction — visibly elongates in a magnetic field with massive precision force.',
    bestPropertyIcon: SpecialPropertySvgKind.magnetWave,
    keyApplications:
        'Naval sonar transducers, solid-surface audio drivers, precision micro-pumps',
  ),
  SpecialElementProfile(
    id: 'cobalt_alloy',
    name: 'Cobalt Alloy',
    symbol: 'CoCr',
    atomicNumber: null,
    identityBadge: 'Co–Cr–Mo Superalloy',
    importanceIdentity: 'Extreme Wear, Turbine-Heat & Surgical Alloy',
    category: ElementCategory.transitionMetal,
    metalColor: Color(0xFF2563EB),
    metalSecondaryColor: Color(0xFFBFDBFE),
    metalColorName: 'Cobalt Blue-White Chrome',
    isMoreExtra: true,
    properties: [
      SpecialPropertyItem(
        label: 'Extreme Wear Proof',
        icon: SpecialPropertySvgKind.turbineShield,
      ),
      SpecialPropertyItem(
        label: 'Turbine-Heat Stability',
        icon: SpecialPropertySvgKind.thermalFlame,
      ),
    ],
    bestPropertyTitle: 'Keeps Razor Hardness Inside Red-Hot Turbines',
    bestPropertyDetail:
        'Cobalt-Chromium & Stellite superalloys resist galling, acid corrosion, and mechanical creep at temperatures that soften ordinary steel.',
    bestPropertyIcon: SpecialPropertySvgKind.turbineShield,
    keyApplications:
        'Jet engine stator vanes, hip & knee joint prosthetics, industrial cutting edges',
  ),
  SpecialElementProfile(
    id: 'niobium',
    name: 'Niobium',
    symbol: 'Nb',
    atomicNumber: 41,
    identityBadge: '41 Nb • Transition Metal',
    importanceIdentity: 'Cryogenic Superconductor & Rocket Alloy Element',
    category: ElementCategory.transitionMetal,
    metalColor: Color(0xFF0EA5E9),
    metalSecondaryColor: Color(0xFFBAE6FD),
    metalColorName: 'Anodized Sky-Grey Metal',
    isMoreExtra: true,
    properties: [
      SpecialPropertyItem(
        label: 'Superconductor (9.2 K)',
        icon: SpecialPropertySvgKind.superconductorLoop,
      ),
      SpecialPropertyItem(
        label: 'Anodized Colour',
        icon: SpecialPropertySvgKind.anodizePrism,
      ),
    ],
    bestPropertyTitle: 'Zero-Resistance MRI & Collider Magnets',
    bestPropertyDetail:
        'Becomes a superconductor at 9.2 K (highest critical temperature among pure elements), powering huge zero-loss magnetic fields.',
    bestPropertyIcon: SpecialPropertySvgKind.superconductorLoop,
    keyApplications:
        'Hospital MRI superconducting coils, LHC particle accelerators, rocket thrusters, HSLA steel',
  ),
  SpecialElementProfile(
    id: 'osmium',
    name: 'Osmium',
    symbol: 'Os',
    atomicNumber: 76,
    identityBadge: '76 Os • Transition Metal',
    importanceIdentity: 'Densest Naturally Occurring Element on Earth',
    category: ElementCategory.transitionMetal,
    metalColor: Color(0xFF0284C7),
    metalSecondaryColor: Color(0xFF7DD3FC),
    metalColorName: 'Bluish-White Lustre',
    isMoreExtra: true,
    properties: [
      SpecialPropertyItem(
        label: 'Record Density 22.59',
        icon: SpecialPropertySvgKind.denseCube,
      ),
      SpecialPropertyItem(
        label: 'Nearly Incompressible',
        icon: SpecialPropertySvgKind.tensileTough,
      ),
    ],
    bestPropertyTitle: 'Heaviest Natural Matter per Cubic Centimetre',
    bestPropertyDetail:
        'At 22.59 g/cm³ — twice as dense as lead — a shoebox of Osmium weighs over 300 kg, with bulk stiffness rivaling diamond.',
    bestPropertyIcon: SpecialPropertySvgKind.denseCube,
    keyApplications:
        'Fountain pen nib tipping, high-wear electrical contacts, precision compass pivots',
  ),
  SpecialElementProfile(
    id: 'sodium',
    name: 'Sodium',
    symbol: 'Na',
    atomicNumber: 11,
    identityBadge: '11 Na • Alkali Metal',
    importanceIdentity: 'Hyper-Reactive Soft Metal & Biological Nerve Ion',
    category: ElementCategory.alkaliMetal,
    metalColor: Color(0xFFF59E0B),
    metalSecondaryColor: Color(0xFFE2E8F0),
    metalColorName: 'Soft Silver / Amber Glow',
    isMoreExtra: true,
    properties: [
      SpecialPropertyItem(
        label: 'Knife-Soft & Reactive',
        icon: SpecialPropertySvgKind.reactiveSpark,
      ),
      SpecialPropertyItem(
        label: 'Yellow-Amber Flame',
        icon: SpecialPropertySvgKind.thermalFlame,
      ),
    ],
    bestPropertyTitle: 'Powers Nerve Signals & Liquid-Metal Reactors',
    bestPropertyDetail:
        'Soft enough to slice like butter and ignites violently on water; as Na⁺ ions it fires every human heartbeat and nerve impulse.',
    bestPropertyIcon: SpecialPropertySvgKind.reactiveSpark,
    keyApplications:
        'Human electrolyte (Na⁺), table salt (NaCl), yellow sodium streetlamps, fast reactor coolant',
  ),
];
