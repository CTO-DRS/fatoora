import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/sync/invoice_sync_models.dart';
import 'package:fatoora/sync/invoice_sync_worker.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _tenant = '00000000-0000-4000-8000-000000000001';
const _user = '00000000-0000-4000-8000-000000000002';
const _device = '00000000-0000-4000-8000-000000000003';

final _helpers = <DbHelper>[];

Future<DbHelper> _openDb() async {
  final helper = await DbHelper.openForTesting();
  _helpers.add(helper);
  return helper;
}

InvoiceDoc _invoice({String notes = '', double paid = 0}) => InvoiceDoc(
  docNumber: '',
  dateIso: DateTime.utc(2026, 11, 28).toIso8601String(),
  clientName: 'عميل محلي',
  currency: 'SAR',
  notes: notes,
  paidAmount: paid,
  items: [
    InvoiceItem(
      id: InvoiceItem.newId(),
      code: 'SKU-1',
      type: 'سكر',
      quantity: 2,
      unitPrice: 15,
      cost: 8,
    ),
  ],
);

Future<void> _enable(DbHelper db) => db.enableOptionalInvoiceSync(
  tenantId: _tenant,
  userId: _user,
  deviceId: _device,
  userConfirmed: true,
);

Future<void> _waitFor(
  FutureOr<bool> Function() condition, {
  int attempts = 100,
}) async {
  for (var i = 0; i < attempts; i++) {
    if (await condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Timed out waiting for asynchronous sync work.');
}

class _FakeTransport implements InvoiceSyncTransport {
  _FakeTransport(this.handler);

  final Future<InvoiceSyncResult> Function(InvoiceSyncRequest) handler;
  final List<InvoiceSyncRequest> requests = [];

  @override
  Future<InvoiceSyncResult> apply(InvoiceSyncRequest request) {
    requests.add(request);
    return handler(request);
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    for (final helper in _helpers) {
      await (await helper.database).close();
    }
    _helpers.clear();
  });

  test(
    'المزامنة معطلة افتراضيًا ولا ترفع البيانات القديمة عند التفعيل',
    () async {
      final db = await _openDb();
      await db.saveInvoice(_invoice());
      expect((await db.getInvoiceSyncProfile())!.enabled, isFalse);
      expect(await db.invoiceOutboxSnapshot(), isEmpty);

      await expectLater(
        db.enableOptionalInvoiceSync(
          tenantId: _tenant,
          userId: _user,
          deviceId: _device,
          userConfirmed: false,
        ),
        throwsA(isA<StateError>()),
      );
      await _enable(db);
      expect(await db.invoiceOutboxSnapshot(), isEmpty);
    },
  );

  test(
    'حفظ الرأس والأسطر والدفعات وoutbox ذري، ودمج التعديلات غير المرسلة',
    () async {
      final db = await _openDb();
      await _enable(db);
      final invoice = _invoice(paid: 5);
      final id = await db.saveInvoice(invoice);
      final first = (await db.invoiceOutboxSnapshot()).single;
      final payload = first.payload!;
      expect(first.localId, id);
      expect(first.entityId, matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(first.operation, InvoiceSyncOperation.upsert);
      expect(payload['invoice'], isA<Map<String, Object?>>());
      expect(payload['items'], hasLength(1));
      expect(payload['payments'], hasLength(1));
      expect((payload['invoice'] as Map).containsKey('id'), isFalse);
      expect((payload['items'] as List).single, isA<Map>());
      expect(
        (payload['items'] as List).single.containsKey('invoice_id'),
        isFalse,
      );

      invoice.notes = 'تعديل قبل الإرسال';
      await db.saveInvoice(invoice);
      final merged = (await db.invoiceOutboxSnapshot()).single;
      expect(merged.id, first.id);
      expect(merged.operationId, isNot(first.operationId));
      expect((merged.payload!['invoice'] as Map)['notes'], 'تعديل قبل الإرسال');

      final sqlite = await db.database;
      await sqlite.execute('''
      CREATE TRIGGER fail_sync_outbox BEFORE INSERT ON sync_outbox
      BEGIN SELECT RAISE(ABORT, 'outbox failure'); END
    ''');
      final rejected = _invoice(notes: 'يجب التراجع');
      await expectLater(
        db.saveInvoice(rejected),
        throwsA(isA<DatabaseException>()),
      );
      expect(
        await sqlite.query(
          'invoices',
          where: 'notes = ?',
          whereArgs: ['يجب التراجع'],
        ),
        isEmpty,
      );
      expect(await sqlite.query('sync_entity_state'), hasLength(1));
      expect(await sqlite.query('sync_outbox'), hasLength(1));
    },
  );

  test(
    'إعادة الاتصال تستأنف الطابور، وretry يعيد نفس المفتاح والطلب',
    () async {
      final db = await _openDb();
      await _enable(db);
      await db.saveInvoice(_invoice());
      final original = (await db.invoiceOutboxSnapshot()).single;
      final firstClaim = (await db.claimNextInvoiceSyncChange())!;
      await db.retryInvoiceSyncChange(
        firstClaim.change.id,
        safeErrorCode: 'transport_error',
        nextAttemptAt: DateTime.now().subtract(const Duration(seconds: 1)),
      );
      final secondClaim = (await db.claimNextInvoiceSyncChange())!;
      expect(secondClaim.change.operationId, original.operationId);
      expect(secondClaim.change.baseServerVersion, 0);
      expect(secondClaim.change.payloadJson, firstClaim.change.payloadJson);
      await db.retryInvoiceSyncChange(
        secondClaim.change.id,
        safeErrorCode: 'transport_error',
        nextAttemptAt: DateTime.now().subtract(const Duration(seconds: 1)),
      );

      final transport = _FakeTransport(
        (_) async => const InvoiceSyncResult.applied(serverVersion: 1),
      );
      final worker = InvoiceSyncWorker(database: db, transport: transport);
      final connectivity = StreamController<bool>.broadcast();
      await worker.start(connectivity.stream);
      connectivity.add(false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(transport.requests, isEmpty);
      connectivity.add(true);
      await _waitFor(() => transport.requests.length == 1);
      await _waitFor(() => db.pendingInvoiceSyncCount().then((n) => n == 0));
      expect(transport.requests.single.operationId, original.operationId);
      expect(transport.requests.single.baseVersion, 0);
      expect(await db.invoiceOutboxSnapshot(), isEmpty);
      await worker.close();
      await connectivity.close();
    },
  );

  test(
    'يعاد إرسال الطلب تلقائيًا بعد backoff مع بقاء الاتصال متاحًا',
    () async {
      final db = await _openDb();
      await _enable(db);
      await db.saveInvoice(_invoice());
      var attempts = 0;
      final transport = _FakeTransport((_) async {
        attempts++;
        if (attempts == 1) throw StateError('temporary transport failure');
        return const InvoiceSyncResult.applied(serverVersion: 1);
      });
      final worker = InvoiceSyncWorker(database: db, transport: transport);
      final connectivity = StreamController<bool>.broadcast();
      await worker.start(connectivity.stream);
      try {
        connectivity.add(true);
        await _waitFor(() => attempts == 1);
        await _waitFor(() => attempts == 2, attempts: 250);
        await _waitFor(() => db.pendingInvoiceSyncCount().then((n) => n == 0));
        expect(transport.requests, hasLength(2));
        expect(
          transport.requests[1].operationId,
          transport.requests[0].operationId,
        );
        expect(transport.requests[1].document, transport.requests[0].document);
      } finally {
        await worker.close();
        await connectivity.close();
      }
    },
  );

  test(
    'التعارض محفوظ ولا يكتب فوق نسخة الخادم ولا يمرر أحداث الفاتورة بعدها',
    () async {
      final db = await _openDb();
      await _enable(db);
      final invoice = _invoice();
      await db.saveInvoice(invoice);
      final transport = _FakeTransport(
        (_) async => const InvoiceSyncResult.conflict(
          serverVersion: 4,
          serverDocument: {
            'invoice': {'notes': 'نسخة الخادم'},
          },
        ),
      );
      final worker = InvoiceSyncWorker(database: db, transport: transport);
      final connectivity = StreamController<bool>.broadcast();
      await worker.start(connectivity.stream);
      connectivity.add(true);
      await _waitFor(() async {
        final rows = await (await db.database).query('sync_outbox');
        return rows.isNotEmpty && rows.first['status'] == 'conflict';
      });

      invoice.notes = 'نسخة محلية معدلة';
      await db.saveInvoice(invoice);
      expect(await db.claimNextInvoiceSyncChange(), isNull);
      final rows = await (await db.database).query(
        'sync_outbox',
        orderBy: 'id ASC',
      );
      expect(rows.first['conflict_server_version'], 4);
      expect(jsonDecode(rows.first['conflict_payload_json'] as String), {
        'invoice': {'notes': 'نسخة الخادم'},
      });
      expect(transport.requests, hasLength(1));
      await worker.close();
      await connectivity.close();
    },
  );

  test(
    'الحذف غير المرسل يلغي الطابور، أما الحذف المرسل فينتج tombstone ثابت الهوية',
    () async {
      final db = await _openDb();
      await _enable(db);
      final unsent = _invoice();
      final unsentId = await db.saveInvoice(unsent);
      await db.deleteInvoice(unsentId);
      expect(await db.invoiceOutboxSnapshot(), isEmpty);

      final synced = _invoice(notes: 'حذف لاحق');
      final localId = await db.saveInvoice(synced);
      final create = (await db.claimNextInvoiceSyncChange())!;
      await db.completeInvoiceSyncChange(create.change, serverVersion: 1);
      final entityId = create.change.entityId;
      await db.deleteInvoice(localId);
      final tombstone = (await db.invoiceOutboxSnapshot()).single;
      expect(tombstone.operation, InvoiceSyncOperation.delete);
      expect(tombstone.payloadJson, isNull);
      expect(tombstone.entityId, entityId);
      final deleteClaim = (await db.claimNextInvoiceSyncChange())!;
      expect(deleteClaim.change.baseServerVersion, 1);
      await db.completeInvoiceSyncChange(deleteClaim.change, serverVersion: 2);

      await db.restoreInvoice(synced);
      final restored = (await db.invoiceOutboxSnapshot()).single;
      expect(restored.operation, InvoiceSyncOperation.upsert);
      expect(restored.entityId, entityId);
      final restoreClaim = (await db.claimNextInvoiceSyncChange())!;
      expect(restoreClaim.change.baseServerVersion, 2);
    },
  );

  test('الاستبدال الشامل يوقف المزامنة ويمنع إعادة التفعيل التلقائي', () async {
    final db = await _openDb();
    await _enable(db);
    await db.saveInvoice(_invoice());
    await db.replaceAllInvoices(const []);
    final profile = await db.getInvoiceSyncProfile();
    expect(profile!.enabled, isFalse);
    await expectLater(_enable(db), throwsA(isA<StateError>()));
  });
}
