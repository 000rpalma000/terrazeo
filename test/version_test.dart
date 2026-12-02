import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:terrazeo/screens/about_screen.dart';

void main() {
  test('«Acerca de» enseña la versión de pubspec.yaml', () {
    final linea = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    final nombre = linea.split(':')[1].trim().split('+').first;
    expect(const AboutScreen().version, nombre);
  });
}
