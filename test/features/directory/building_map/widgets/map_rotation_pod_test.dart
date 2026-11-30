// Το πεδίο περιστροφής του χάρτη διαβάζει τη γωνία όπως τα αδελφά πεδία του
// χάρτη (μήκη, διαστάσεις, πάχος τοίχου): με κόμμα ή τελεία.
//
//   flutter test test/features/directory/building_map/widgets/map_rotation_pod_test.dart

import 'package:call_logger/features/directory/building_map/widgets/map_rotation_pod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('«45,5» διαβάζεται όπως το «45.5»', () {
    expect(parseMapRotationDegrees('45,5'), 45.5);
    expect(parseMapRotationDegrees(' 45.5 '), 45.5);
  });

  test('ό,τι δεν είναι γωνία απορρίπτεται, και το NaN/Infinity μαζί', () {
    expect(parseMapRotationDegrees('abc'), isNull);
    expect(parseMapRotationDegrees(''), isNull);
    expect(parseMapRotationDegrees('NaN'), isNull);
    expect(parseMapRotationDegrees('Infinity'), isNull);
    expect(parseMapRotationDegrees('-Infinity'), isNull);
  });
}
