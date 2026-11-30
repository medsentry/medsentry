class MunicipalityAddressData {
  final String name;
  final String zipCode;
  final Map<String, List<String>> barangayPuroks;

  const MunicipalityAddressData({
    required this.name,
    required this.zipCode,
    required this.barangayPuroks,
  });
}

const List<String> suffixOptions = [
  'None',
  'Jr.',
  'Sr.',
  'II',
  'III',
  'IV',
  'V',
];

const List<String> defaultPuroks = [
  'Purok 1',
  'Purok 2',
  'Purok 3',
  'Purok 4',
  'Purok 5',
  'Purok 6',
  'Purok 7',
];

Map<String, List<String>> _barangays(List<String> names) {
  return {for (final name in names) name: defaultPuroks};
}

final Map<String, MunicipalityAddressData> municipalityAddressData = {
  'Cantilan': MunicipalityAddressData(
    name: 'Cantilan',
    zipCode: '8317',
    barangayPuroks: _barangays([
      'Bugsukan',
      'Buntalid',
      'Cabangahan',
      'Cabas-an',
      'Calagdaan',
      'Consuelo',
      'General Island',
      'Lininti-an',
      'Lobo',
      'Magasang',
      'Magosilom',
      'Pag-antayan',
      'Palasao',
      'Parang',
      'San Pedro',
      'Tapi',
      'Tigabong',
    ]),
  ),
  'Carrascal': MunicipalityAddressData(
    name: 'Carrascal',
    zipCode: '8318',
    barangayPuroks: _barangays([
      'Adlay',
      'Babuyan',
      'Bacolod',
      'Baybay',
      'Bon-ot',
      'Caglayag',
      'Dahican',
      'Doyos',
      'Embarcadero',
      'Gamuton',
      'Panikian',
      'Pantukan',
      'Saca',
      'Tag-Anito',
    ]),
  ),
  'Carmen': MunicipalityAddressData(
    name: 'Carmen',
    zipCode: '8315',
    barangayPuroks: _barangays([
      'Antao',
      'Cancavan',
      'Carmen',
      'Esperanza',
      'Hinapoyan',
      'Puyat',
      'San Vicente',
      'Santa Cruz',
    ]),
  ),
  'Lanuza': MunicipalityAddressData(
    name: 'Lanuza',
    zipCode: '8314',
    barangayPuroks: _barangays([
      'Agsam',
      'Bocawe',
      'Bunga',
      'Gamuton',
      'Habag',
      'Mampi',
      'Nurcia',
      'Pakwan',
      'Sibahay',
      'Zone I',
      'Zone II',
      'Zone III',
      'Zone IV',
    ]),
  ),
  'Madrid': MunicipalityAddressData(
    name: 'Madrid',
    zipCode: '8316',
    barangayPuroks: _barangays([
      'Bagsac',
      'Bayogo',
      'Linibonan',
      'Magsaysay',
      'Manga',
      'Panayogon',
      'Patong Patong',
      'Quirino',
      'San Antonio',
      'San Juan',
      'San Roque',
      'San Vicente',
      'Songkit',
      'Union',
    ]),
  ),
};

int _compareNames(String a, String b) =>
    a.toLowerCase().compareTo(b.toLowerCase());

/// Every supported municipality, A to Z.
List<String> get sortedMunicipalities =>
    municipalityAddressData.keys.toList()..sort(_compareNames);

/// The barangays of [municipality], A to Z; empty when it is unknown.
List<String> sortedBarangaysOf(String? municipality) {
  final barangays = municipalityAddressData[municipality]?.barangayPuroks.keys;
  if (barangays == null) return const [];
  return barangays.toList()..sort(_compareNames);
}

/// The supported municipality an RHU serves, read from its address or, if
/// that names none, its facility name (e.g. "RHU Cantilan"). RHU addresses
/// are free text, so this matches municipality names as whole words. When
/// several match, the last one wins: addresses run "Barangay, Municipality,
/// Province", and a barangay can share a name with another municipality.
String? municipalityForFacility({String? address, String? name}) {
  for (final text in [address, name]) {
    if (text == null || text.trim().isEmpty) continue;
    final lower = text.toLowerCase();
    String? found;
    var foundAt = -1;
    for (final municipality in municipalityAddressData.keys) {
      final pattern = RegExp(
        '(?<![a-z])${RegExp.escape(municipality.toLowerCase())}(?![a-z])',
      );
      for (final match in pattern.allMatches(lower)) {
        if (match.start > foundAt) {
          found = municipality;
          foundAt = match.start;
        }
      }
    }
    if (found != null) return found;
  }
  return null;
}

String? formatMiddleInitial(String? value) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty || trimmed == 'None') return null;

  final clean = trimmed.replaceAll('.', '').trim();
  if (clean.isEmpty) return null;

  if (clean.length == 1 && RegExp(r'[A-Za-z]').hasMatch(clean)) {
    return '${clean.toUpperCase()}.';
  }

  // Capitalize first letter of middle name/initial
  return '${clean[0].toUpperCase()}${clean.substring(1)}';
}

String? normalizeSuffix(String? value) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty || trimmed == 'None') return null;
  return trimmed;
}
