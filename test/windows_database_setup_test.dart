import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/database/db_helper.dart';

void main() {
  test('Windows target opens SQLite through the FFI factory', () async {
    final previousPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    DbHelper? helper;
    try {
      helper = await DbHelper.openForTesting();
      expect(await helper.hasBusinessData(), isFalse);
    } finally {
      if (helper != null) {
        await (await helper.database).close();
      }
      debugDefaultTargetPlatformOverride = previousPlatform;
    }
  });
}
