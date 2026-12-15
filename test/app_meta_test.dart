import 'dart:io';

import 'package:fatoora/utils/app_meta.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AppMeta.version matches the app version in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+\d+)?\s*$',
      multiLine: true,
    ).firstMatch(pubspec);

    expect(match, isNotNull);
    expect(AppMeta.version, match!.group(1));
  });
}
