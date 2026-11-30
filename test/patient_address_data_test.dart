import 'package:flutter_test/flutter_test.dart';
import 'package:medsentry/src/utils/patient_address_data.dart';

void main() {
  test('barangays are listed A to Z, ignoring case', () {
    final barangays = sortedBarangaysOf('Cantilan');

    expect(barangays, isNotEmpty);
    expect(
      barangays,
      [...barangays]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
    );
    expect(sortedBarangaysOf('Nowhere'), isEmpty);
    expect(sortedBarangaysOf(null), isEmpty);
  });

  test('an RHU\'s municipality is read from its address, then its name', () {
    expect(
      municipalityForFacility(address: 'Poblacion, Cantilan, Surigao del Sur'),
      'Cantilan',
    );
    expect(
      municipalityForFacility(address: 'National Highway', name: 'RHU Madrid'),
      'Madrid',
    );
    expect(municipalityForFacility(address: 'carmen, surigao del sur'), 'Carmen');
    expect(municipalityForFacility(address: 'Somewhere else'), isNull);
  });

  test('the municipality named last in an address wins', () {
    // A barangay can share a name with another municipality.
    expect(
      municipalityForFacility(address: 'Brgy. Carmen, Lanuza, Surigao del Sur'),
      'Lanuza',
    );
  });

  test('a municipality name inside a longer word does not count', () {
    expect(municipalityForFacility(address: 'Carmenville Subdivision'), isNull);
  });
}
