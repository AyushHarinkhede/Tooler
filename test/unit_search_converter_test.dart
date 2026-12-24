import 'package:flutter_test/flutter_test.dart';
import 'package:tooler/utils/unit_search_converter.dart';

void main() {
  group('UnitSearchConverter', () {
    test('converts length, mass, speed, volume, area, and time queries', () {
      final kmMi = UnitSearchConverter.tryConvert('5 km to mi');
      expect(kmMi, isNotNull);
      expect(kmMi!.category, 'Length');
      expect(kmMi.outputValue, closeTo(3.106856, 1e-4));
      expect(kmMi.formattedResult, '3.107 mi');

      final kgLb = UnitSearchConverter.tryConvert('10 kg in lbs');
      expect(kgLb, isNotNull);
      expect(kgLb!.outputValue, closeTo(22.0462, 1e-3));

      final speed = UnitSearchConverter.tryConvert('100 km/h to mph');
      expect(speed, isNotNull);
      expect(speed!.outputValue, closeTo(62.1371, 1e-3));

      final vol = UnitSearchConverter.tryConvert('1 gal to l');
      expect(vol, isNotNull);
      expect(vol!.outputValue, closeTo(3.7854, 1e-3));

      final area = UnitSearchConverter.tryConvert('1 ha to acre');
      expect(area, isNotNull);
      expect(area!.outputValue, closeTo(2.47105, 1e-4));

      final time = UnitSearchConverter.tryConvert('2.5 hours to min');
      expect(time, isNotNull);
      expect(time!.formattedResult, '150 min');
    });

    test('converts temperature including negative values', () {
      final neg = UnitSearchConverter.tryConvert('-40 c to f');
      expect(neg, isNotNull);
      expect(neg!.outputValue, closeTo(-40.0, 1e-6));
      expect(neg.formattedResult, '-40 °F');

      final room = UnitSearchConverter.tryConvert('72°f to c');
      expect(room, isNotNull);
      expect(room!.outputValue, closeTo(22.222, 1e-2));

      final kelvin = UnitSearchConverter.tryConvert('0 c to k');
      expect(kelvin, isNotNull);
      expect(kelvin!.formattedResult, '273.15 K');
    });

    test('uses binary 1024-based data units matching ConvertersScreen', () {
      final data = UnitSearchConverter.tryConvert('2 gb to mb');
      expect(data, isNotNull);
      expect(data!.formattedResult, '2048 MB');
    });

    test('supports single-unit implicit companion target and rejects mismatches', () {
      final implicit = UnitSearchConverter.tryConvert('5 km');
      expect(implicit, isNotNull);
      expect(implicit!.toLabel, 'mi');

      expect(UnitSearchConverter.tryConvert('5 km to kg'), isNull);
      expect(UnitSearchConverter.tryConvert('calculator'), isNull);
      expect(UnitSearchConverter.tryConvert(''), isNull);
    });
  });
}
