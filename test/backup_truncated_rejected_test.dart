/// اختبارات: صحة النسخ الاحتياطي — رفض النسخ المبتورة وإصدار DB غير صالح (مراجعة 6635084).
library;

import 'dart:convert';

import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/database/migrations.dart' show kDbVersion;
import 'package:fatoora/services/backup_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// يبني نسخة v18 كاملة (كل جداول backupTableNames بقوائم فارغة).
Map<String, Object?> _fullV18Payload() {
  final tables = <String, List<Map<String, Object?>>>{
    for (final t in DbHelper.backupTableNames) t: <Map<String, Object?>>[],
  };
  return BackupService.buildFullBackupJson(tables, defaultCurrency: 'SAR');
}

/// يبني نسخة v17 كاملة (بلا جداول v18 الأربعة — مسموح بغيابها).
Map<String, Object?> _fullV17Payload() {
  final v18 = _fullV18Payload();
  final tables = Map<String, Object?>.from(v18['business_tables']! as Map);
  // إزالة جداول v18 لمحاكاة نسخة v17 الأقدم.
  for (final t in const [
    'loyalty_accounts',
    'loyalty_transactions',
    'coupons',
    'installments',
  ]) {
    tables.remove(t);
  }
  return Map<String, Object?>.from(v18)
    ..['database_version'] = 17
    ..['business_tables'] = tables;
}

void main() {
  test('نسخة v17 (بلا جداول v18) تُقبل — الجداول المفقودة مسموح بها', () {
    final payload = _fullV17Payload();
    expect(payload['database_version'], 17);
    final tables = payload['business_tables']! as Map;
    expect(tables.containsKey('loyalty_accounts'), isFalse);
    expect(tables.containsKey('coupons'), isFalse);
    // parseBackup يقبلها دون استثناء.
    final data = BackupService.parseBackup(jsonEncode(payload));
    expect(data.hasFullSnapshot, isTrue);
  });

  test('نسخة v18 مبتورة (بلا جدول invoices) تُرفض', () {
    final payload = _fullV18Payload();
    final tables = Map<String, Object?>.from(
      payload['business_tables']! as Map,
    );
    tables.remove('invoices'); // جدول أساسي قديم — يجب أن يكون موجوداً.
    payload['business_tables'] = tables;
    expect(
      () => BackupService.parseBackup(jsonEncode(payload)),
      throwsA(isA<FormatException>()),
    );
  });

  test('نسخة v18 مبتورة (بلا جدول customers) تُرفض', () {
    final payload = _fullV18Payload();
    final tables = Map<String, Object?>.from(
      payload['business_tables']! as Map,
    );
    tables.remove('customers');
    payload['business_tables'] = tables;
    expect(
      () => BackupService.parseBackup(jsonEncode(payload)),
      throwsA(isA<FormatException>()),
    );
  });

  test('نسخة v18 مبتورة (بلا audit_log) تُرفض', () {
    final payload = _fullV18Payload();
    final tables = Map<String, Object?>.from(
      payload['business_tables']! as Map,
    );
    tables.remove('audit_log');
    payload['business_tables'] = tables;
    expect(
      () => BackupService.parseBackup(jsonEncode(payload)),
      throwsA(isA<FormatException>()),
    );
  });

  test('database_version مفقود يُرفض', () {
    final payload = _fullV18Payload()..remove('database_version');
    expect(
      () => BackupService.parseBackup(jsonEncode(payload)),
      throwsA(isA<FormatException>()),
    );
  });

  test('database_version غير رقمي (نص) يُرفض', () {
    final payload = _fullV18Payload()..['database_version'] = '17';
    expect(
      () => BackupService.parseBackup(jsonEncode(payload)),
      throwsA(isA<FormatException>()),
    );
  });

  test('database_version = 0 يُرفض', () {
    final payload = _fullV18Payload()..['database_version'] = 0;
    expect(
      () => BackupService.parseBackup(jsonEncode(payload)),
      throwsA(isA<FormatException>()),
    );
  });

  test('database_version أحدث من التطبيق (kDbVersion+1) يُرفض', () {
    final payload = _fullV18Payload()..['database_version'] = kDbVersion + 1;
    expect(
      () => BackupService.parseBackup(jsonEncode(payload)),
      throwsA(isA<FormatException>()),
    );
  });

  test('جدول زائد غير معروف يُرفض', () {
    final payload = _fullV18Payload();
    final tables = Map<String, Object?>.from(
      payload['business_tables']! as Map,
    );
    tables['unknown_table'] = <Object?>[];
    payload['business_tables'] = tables;
    expect(
      () => BackupService.parseBackup(jsonEncode(payload)),
      throwsA(isA<FormatException>()),
    );
  });
}
