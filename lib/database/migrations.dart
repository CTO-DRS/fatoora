/// ترحيلات قاعدة البيانات — مخطط التطبيق وإصلاحات البيانات التاريخية
/// والتوسعات المضافة على دفعات متوافقة.
///
/// القواعد الصارمة المحفوظة (لا تُخترق أبداً):
/// - لا يُحذف جدول ولا يُعاد تسمية حقل — الأعمدة الجديدة بقيم افتراضية.
/// - كل الترحيل داخل معاملة واحدة: فشل خطوة يعني تراجعاً كاملاً.
/// - إصلاح البيانات القديمة موثق في سجل التدقيق بعدد الصفوف.
///
/// العيوب الجذرية التي يصلحها الترحيل (مكتشفة بالمراجعة الحسابية):
/// 1. قيود المصروفات كانت معكوسة (المصروف دائن والصندوق مدين) — تُقلب.
/// 2. قيود المشتريات كانت ناقصة ضريبة المدخلات (غير متوازنة بمقدار الضريبة).
/// 3. المبيعات والتحصيل لم تكن تُقيَّد أصلاً — تُكمل لكل المستندات القديمة.
library;

import 'package:sqflite/sqflite.dart';

import '../accounting/double_entry.dart';
import '../inventory/inventory_models.dart';
import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../models/journal.dart';

/// إصدار المخطط الحالي — يرفع مع كل ترحيل جديد فقط.
const int kDbVersion = 29;

/// نصف سنت للتسامح.
const double _eps = 0.005;

/// هل جدول موجود فعلاً؟
Future<bool> _tableExists(DatabaseExecutor db, String name) async {
  final rows = await db.query(
    'sqlite_master',
    columns: ['name'],
    where: 'type = ? AND name = ?',
    whereArgs: ['table', name],
  );
  return rows.isNotEmpty;
}

/// هل عمود موجود في جدول؟
Future<bool> _columnExists(
  DatabaseExecutor db,
  String table,
  String column,
) async {
  final rows = await db.rawQuery('PRAGMA table_info($table)');
  return rows.any((r) => '${r['name']}' == column);
}

/// الترحيل الكامل إلى الإصدار 9 — آمن للاستدعاء المتكرر (idempotent).
/// يعمل داخل معاملة المستدعي (onCreate أو onUpgrade).
Future<String> migrateToV9(
  DatabaseExecutor db, {
  required String nowIso,
}) async {
  var repairedExpenses = 0;
  var backfilledSaleDocs = 0;
  var backfilledPaymentDocs = 0;
  var repairedPurchaseVat = 0;
  var backfilledPurchases = 0;

  // ---------- 1) جداول جديدة (بلا حذف أي شيء) ----------
  if (!await _tableExists(db, 'accounts')) {
    await db.execute('''
      CREATE TABLE accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        key TEXT NOT NULL UNIQUE,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        parent_key TEXT,
        is_system INTEGER NOT NULL DEFAULT 1,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )
    ''');
  }
  if (!await _tableExists(db, 'cost_centers')) {
    await db.execute('''
      CREATE TABLE cost_centers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        key TEXT NOT NULL UNIQUE,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        parent_id INTEGER,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )
    ''');
  }

  // ---------- 2) أعمدة القيود الجديدة (بقيم افتراضية آمنة) ----------
  if (await _tableExists(db, 'journal')) {
    if (!await _columnExists(db, 'journal', 'entry_group')) {
      await db.execute(
        "ALTER TABLE journal ADD COLUMN entry_group TEXT NOT NULL DEFAULT ''",
      );
    }
    if (!await _columnExists(db, 'journal', 'cost_center_id')) {
      await db.execute('ALTER TABLE journal ADD COLUMN cost_center_id INTEGER');
    }
  }

  // ---------- 3) بذر الحسابات الافتراضية (إضافة فقط — لا تعديل قديم) ----------
  for (final a in kDefaultAccountRows) {
    final exists = await db.query(
      'accounts',
      where: 'key = ?',
      whereArgs: [a['key']],
      limit: 1,
    );
    if (exists.isEmpty) {
      await db.insert('accounts', {...a, 'created_at': nowIso});
    }
  }

  // ---------- 4) إصلاح قيود المصروفات المعكوسة ----------
  if (await _tableExists(db, 'journal')) {
    repairedExpenses = await db.rawUpdate('''
      UPDATE journal SET debit = credit, credit = debit
      WHERE source_type = 'expense' AND (
        (account = 'expenses' AND credit > 0 AND debit = 0)
        OR (account IN ('cash', 'bank') AND debit > 0 AND credit = 0)
      )
    ''');
  }

  // ---------- 5) استكمال قيود المبيعات وإشعاراتها والتحصيل ----------
  if (await _tableExists(db, 'invoices') && await _tableExists(db, 'journal')) {
    final docRows = await db.query('invoices');
    for (final row in docRows) {
      final id = row['id'] as int?;
      if (id == null) continue;
      final docType = '${row['doc_type'] ?? ''}';
      if (docType == 'quotation' || docType == 'inventory') continue;

      final items = await db.query(
        'invoice_items',
        where: 'invoice_id = ?',
        whereArgs: [id],
        orderBy: 'order_index ASC',
      );
      final itemModels = [for (final it in items) InvoiceItem.fromMap(it)];
      final doc = InvoiceDoc.fromMap(
        Map<String, Object?>.from(row),
        itemModels,
      );
      final grand = doc.grandTotal;
      if (grand <= _eps) continue;

      final existing = await db.query(
        'journal',
        columns: ['id'],
        where: 'source_id = ? AND (source_type = ? OR source_type = ?)',
        whereArgs: [id, JournalSource.sale, JournalSource.creditNote],
        limit: 1,
      );
      if (existing.isNotEmpty) continue;

      if (docType == DocType.creditNote.name) {
        final result = PostingPlans.planCreditNote(
          dateIso: doc.dateIso,
          currency: doc.currency,
          sourceId: id,
          netTotal: doc.netTotal,
          vatAmount: doc.vatAmount,
          grandTotal: grand,
          refundedAmount: doc.paidAmount.clamp(0, grand).toDouble(),
          description: 'إشعار دائن ${doc.docNumber}',
        );
        final entry = result.entry;
        if (entry != null) {
          for (final line in entry.flatten()) {
            await db.insert('journal', line.toMap(nowIso: nowIso));
          }
          backfilledSaleDocs++;
        }
      } else {
        final result = PostingPlans.planSale(
          dateIso: doc.dateIso,
          currency: doc.currency,
          sourceId: id,
          netTotal: doc.netTotal,
          vatAmount: doc.vatAmount,
          grandTotal: grand,
          description: 'بيع ${doc.docNumber} — ${doc.clientName}',
        );
        final entry = result.entry;
        if (entry != null) {
          for (final line in entry.flatten()) {
            await db.insert('journal', line.toMap(nowIso: nowIso));
          }
          backfilledSaleDocs++;
        }
      }

      // مبلغ الإشعار الدائن المسدد يدخل في قيده بوصفه مبلغاً مردوداً؛
      // لا يُعاد تسجيله كتحصيل عميل.
      if (docType == DocType.creditNote.name) continue;

      // قيود التحصيل لكل دفعة مسجلة (إن لم تُقيَّد قبلاً).
      final paymentRows = await db.query(
        'payments',
        where: 'invoice_id = ?',
        whereArgs: [id],
        orderBy: 'date_iso ASC, id ASC',
      );
      if (paymentRows.isEmpty) continue;
      final paymentPosted = await db.query(
        'journal',
        columns: ['id'],
        where: 'source_type = ? AND source_id = ?',
        whereArgs: [JournalSource.payment, id],
        limit: 1,
      );
      if (paymentPosted.isNotEmpty) continue;
      for (final p in paymentRows) {
        final amount = (p['amount'] as num?)?.toDouble() ?? 0;
        if (amount <= _eps) continue;
        final isBank = '${p['method'] ?? ''}' == 'bankTransfer';
        final result = PostingPlans.planPayment(
          dateIso: '${p['date_iso'] ?? doc.dateIso}',
          currency: doc.currency,
          sourceId: id,
          amount: amount,
          isBank: isBank,
          description: 'تحصيل من ${doc.clientName} (${doc.docNumber})',
        );
        final entry = result.entry;
        if (entry != null) {
          for (final line in entry.flatten()) {
            await db.insert('journal', line.toMap(nowIso: nowIso));
          }
        }
      }
      backfilledPaymentDocs++;
    }
  }

  // ---------- 6) استكمال ضريبة المدخلات لقيود المشتريات ----------
  if (await _tableExists(db, 'purchases') &&
      await _tableExists(db, 'journal')) {
    final purchaseRows = await db.query('purchases');
    for (final row in purchaseRows) {
      final id = row['id'] as int?;
      if (id == null) continue;
      final lines = await db.query(
        'purchase_items',
        where: 'purchase_id = ?',
        whereArgs: [id],
        orderBy: 'id ASC',
      );
      final purchase = PurchaseDoc(
        id: id,
        supplierName: '${row['supplier_name'] ?? ''}',
        dateIso: '${row['date_iso'] ?? ''}',
        docNumber: '${row['doc_number'] ?? ''}',
        refNumber: '${row['ref_number'] ?? ''}',
        currency: '${row['currency'] ?? ''}',
        vatRate: (row['vat_rate'] as num?)?.toDouble() ?? 0,
        paidAmount: (row['paid_amount'] as num?)?.toDouble() ?? 0,
        notes: '${row['notes'] ?? ''}',
        lines: [
          for (final l in lines)
            PurchaseLine(
              itemName: '${l['item_name'] ?? ''}',
              quantity: (l['quantity'] as num?)?.toDouble() ?? 0,
              unitCost: (l['unit_cost'] as num?)?.toDouble() ?? 0,
            ),
        ],
      );
      if (purchase.total <= _eps) continue;

      final journalRows = await db.query(
        'journal',
        columns: ['id', 'account'],
        where: 'source_type = ? AND source_id = ?',
        whereArgs: [JournalSource.purchase, id],
      );
      if (journalRows.isEmpty) {
        // قيد مشتريات كامل مفقود — يبنى متوازناً من الصفر.
        final result = PostingPlans.planPurchase(
          dateIso: purchase.dateIso,
          currency: purchase.currency,
          sourceId: id,
          subtotal: purchase.subtotal,
          vatAmount: purchase.vatAmount,
          total: purchase.total,
          paidAmount: purchase.paidAmount.clamp(0, purchase.total).toDouble(),
          description:
              'مشتريات ${purchase.docNumber} — ${purchase.supplierName}',
        );
        final entry = result.entry;
        if (entry != null) {
          for (final line in entry.flatten()) {
            await db.insert('journal', line.toMap(nowIso: nowIso));
          }
          backfilledPurchases++;
        }
      } else if (purchase.vatAmount > _eps) {
        final hasVat = journalRows.any(
          (r) => '${r['account']}' == 'vat_receivable',
        );
        if (!hasVat) {
          // القيد موجود لكنه ناقص الضريبة — يُكمل سطر الضريبة فقط.
          await db.insert(
            'journal',
            JournalEntry(
              dateIso: purchase.dateIso,
              account: 'vat_receivable',
              debit: purchase.vatAmount,
              currency: purchase.currency.trim(),
              description: 'ضريبة المدخلات — استكمال ترحيل v9',
              sourceType: JournalSource.purchase,
              sourceId: id,
              entryGroup: '${JournalSource.purchase}_$id',
            ).toMap(nowIso: nowIso),
          );
          repairedPurchaseVat++;
        }
      }
    }
  }

  // ---------- 7) توثيق الترحيل في سجل التدقيق ----------
  final summary = partsCleanup([
    if (repairedExpenses > 0)
      'إصلاح اتجاه قيود المصروفات: $repairedExpenses صف',
    if (backfilledSaleDocs > 0)
      'استكمال قيود المبيعات والإشعارات: $backfilledSaleDocs مستند',
    if (backfilledPaymentDocs > 0)
      'استكمال قيود التحصيل: $backfilledPaymentDocs مستند',
    if (repairedPurchaseVat > 0)
      'استكمال ضريبة المدخلات للمشتريات: $repairedPurchaseVat قيد',
    if (backfilledPurchases > 0)
      'بناء قيود مشتريات مفقودة: $backfilledPurchases قيد',
    if (repairedExpenses == 0 &&
        backfilledSaleDocs == 0 &&
        backfilledPaymentDocs == 0 &&
        repairedPurchaseVat == 0 &&
        backfilledPurchases == 0)
      'لا تعديلات — البيانات سليمة',
  ]);
  await db.insert('audit_log', {
    'entity': 'ledger',
    'entity_id': 0,
    'action': 'migrate_v9',
    'summary': 'ترحيل الإصدار 9 — دليل الحسابات ومراكز التكلفة: $summary',
    'before_json': '',
    'after_json': '',
    'created_at': nowIso,
  });

  return summary;
}

/// ترحيل الإصدار 10: تصحيح دفتر المستندات القائم، وتسوية السداد القديم،
/// ومنع تكرار أرقام المستندات الجديدة دون إعادة كتابة أرقام تاريخية.
Future<String> migrateToV10(
  DatabaseExecutor db, {
  required String nowIso,
}) async {
  if (await _tableExists(db, 'invoices')) {
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS invoices_unique_number_insert
      BEFORE INSERT ON invoices
      WHEN TRIM(NEW.doc_number) <> '' AND EXISTS (
        SELECT 1 FROM invoices
        WHERE doc_type = NEW.doc_type
          AND LOWER(TRIM(doc_number)) = LOWER(TRIM(NEW.doc_number))
      )
      BEGIN
        SELECT RAISE(ABORT, 'duplicate invoice document number');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS invoices_unique_number_update
      BEFORE UPDATE OF doc_type, doc_number ON invoices
      WHEN TRIM(NEW.doc_number) <> '' AND EXISTS (
        SELECT 1 FROM invoices
        WHERE id <> NEW.id
          AND doc_type = NEW.doc_type
          AND LOWER(TRIM(doc_number)) = LOWER(TRIM(NEW.doc_number))
      ) AND (NEW.doc_type <> OLD.doc_type OR
             LOWER(TRIM(NEW.doc_number)) <> LOWER(TRIM(OLD.doc_number)))
      BEGIN
        SELECT RAISE(ABORT, 'duplicate invoice document number');
      END
    ''');
  }
  if (await _tableExists(db, 'purchases')) {
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS purchases_unique_number_insert
      BEFORE INSERT ON purchases
      WHEN TRIM(NEW.doc_number) <> '' AND EXISTS (
        SELECT 1 FROM purchases
        WHERE LOWER(TRIM(doc_number)) = LOWER(TRIM(NEW.doc_number))
      )
      BEGIN
        SELECT RAISE(ABORT, 'duplicate purchase document number');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS purchases_unique_number_update
      BEFORE UPDATE OF doc_number ON purchases
      WHEN TRIM(NEW.doc_number) <> '' AND EXISTS (
        SELECT 1 FROM purchases
        WHERE id <> NEW.id
          AND LOWER(TRIM(doc_number)) = LOWER(TRIM(NEW.doc_number))
      ) AND LOWER(TRIM(NEW.doc_number)) <> LOWER(TRIM(OLD.doc_number))
      BEGIN
        SELECT RAISE(ABORT, 'duplicate purchase document number');
      END
    ''');
  }

  var repairedDocs = 0;
  var migratedQuickPayments = 0;
  var removedOrphanRows = 0;
  final hasInvoices = await _tableExists(db, 'invoices');
  final hasJournal = await _tableExists(db, 'journal');
  final hasItems = await _tableExists(db, 'invoice_items');
  final hasPayments = await _tableExists(db, 'payments');
  if (hasInvoices && hasJournal && hasItems) {
    removedOrphanRows = await db.rawDelete(
      '''
      DELETE FROM journal
      WHERE source_type IN (?, ?, ?)
        AND NOT EXISTS (SELECT 1 FROM invoices WHERE invoices.id = journal.source_id)
    ''',
      [JournalSource.sale, JournalSource.creditNote, JournalSource.payment],
    );

    final documents = await db.query('invoices');
    for (final row in documents) {
      final id = row['id'] as int?;
      if (id == null) continue;
      final type = '${row['doc_type'] ?? ''}';
      final draft = (row['is_draft'] as num?)?.toInt() == 1;
      final cancelled =
          '${row['doc_status'] ?? ''}' == DocStatus.cancelled.name;
      if (cancelled) {
        final paymentRows = hasPayments
            ? await db.query(
                'payments',
                columns: ['id'],
                where: 'invoice_id = ?',
                whereArgs: [id],
                limit: 1,
              )
            : const <Map<String, Object?>>[];
        final paidAmount = (row['paid_amount'] as num?)?.toDouble() ?? 0;
        // لا نستنتج ردًّا نقديًا من حالة الإلغاء وحدها؛ احتفظ بالقيود
        // التاريخية للمدفوعات حتى يسجل المستخدم الإشعار الدائن المقابل.
        if (paymentRows.isNotEmpty || paidAmount > _eps) continue;
      }
      await db.delete(
        'journal',
        where: 'source_id = ? AND source_type IN (?, ?, ?)',
        whereArgs: [
          id,
          JournalSource.sale,
          JournalSource.creditNote,
          JournalSource.payment,
        ],
      );
      if (draft ||
          cancelled ||
          (type != DocType.invoice.name &&
              type != DocType.creditNote.name &&
              type != DocType.debitNote.name)) {
        continue;
      }

      final itemRows = await db.query(
        'invoice_items',
        where: 'invoice_id = ?',
        whereArgs: [id],
        orderBy: 'order_index ASC',
      );
      final items = [for (final item in itemRows) InvoiceItem.fromMap(item)];
      final doc = InvoiceDoc.fromMap(Map<String, Object?>.from(row), items);
      final grand = doc.grandTotal;
      if (grand <= _eps) continue;

      var paymentRows = hasPayments
          ? await db.query(
              'payments',
              where: 'invoice_id = ?',
              whereArgs: [id],
              orderBy: 'date_iso ASC, id ASC',
            )
          : <Map<String, Object?>>[];
      var paid = 0.0;
      if (type == DocType.creditNote.name) {
        if (hasPayments) {
          await db.delete('payments', where: 'invoice_id = ?', whereArgs: [id]);
        }
        paymentRows = <Map<String, Object?>>[];
        paid = doc.paidAmount.isFinite ? doc.paidAmount : 0;
      } else {
        for (final payment in paymentRows) {
          final amount = (payment['amount'] as num?)?.toDouble() ?? 0;
          if (amount.isFinite && amount > 0) paid += amount;
        }
      }
      if (type != DocType.creditNote.name &&
          paymentRows.isEmpty &&
          doc.paidAmount.isFinite &&
          doc.paidAmount > 0) {
        final amount = doc.paidAmount;
        if (hasPayments) {
          final paymentId = await db.insert('payments', {
            'invoice_id': id,
            'amount': amount,
            'date_iso': doc.dateIso,
            'method': 'cash',
            'note': 'ترحيل مبلغ السداد السريع القديم',
            'created_at': nowIso,
          });
          paymentRows = [
            {
              'id': paymentId,
              'amount': amount,
              'date_iso': doc.dateIso,
              'method': 'cash',
            },
          ];
          migratedQuickPayments++;
        }
        paid = amount;
      } else if (hasPayments && (doc.paidAmount - paid).abs() > _eps) {
        await db.update(
          'invoices',
          {'paid_amount': paid},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      doc.paidAmount = paid;

      var costOfItems = 0.0;
      for (final item in items) {
        final quantity = item.quantity ?? item.wholesaleQty ?? 0;
        if (!quantity.isFinite || quantity <= 0) continue;
        var unitCost = item.cost;
        if (unitCost == null || !unitCost.isFinite || unitCost < 0) {
          final key = stockKeyFor(name: item.type, code: item.code);
          if (key.isNotEmpty && await _tableExists(db, 'catalog_items')) {
            final catalog = await db.query(
              'catalog_items',
              columns: ['avg_cost'],
              where: 'key = ?',
              whereArgs: [key],
              limit: 1,
            );
            unitCost = catalog.isEmpty
                ? null
                : (catalog.first['avg_cost'] as num?)?.toDouble();
          }
        }
        if (unitCost != null && unitCost.isFinite && unitCost >= 0) {
          costOfItems += unitCost * quantity;
        }
      }
      final result = type == DocType.creditNote.name
          ? PostingPlans.planCreditNote(
              dateIso: doc.dateIso,
              currency: doc.currency,
              sourceId: id,
              netTotal: doc.netTotal,
              vatAmount: doc.vatAmount,
              grandTotal: grand,
              refundedAmount: paid.clamp(0, grand).toDouble(),
              returnedCost: costOfItems,
              description: 'إشعار دائن ${doc.docNumber}',
            )
          : (type == DocType.debitNote.name
                ? PostingPlans.planDebitNote(
                    dateIso: doc.dateIso,
                    currency: doc.currency,
                    sourceId: id,
                    netTotal: doc.netTotal,
                    vatAmount: doc.vatAmount,
                    grandTotal: grand,
                    description: 'إشعار مدين ${doc.docNumber}',
                  )
                : PostingPlans.planSale(
                    dateIso: doc.dateIso,
                    currency: doc.currency,
                    sourceId: id,
                    netTotal: doc.netTotal,
                    vatAmount: doc.vatAmount,
                    grandTotal: grand,
                    costOfGoods: costOfItems,
                    description: 'بيع ${doc.docNumber} — ${doc.clientName}',
                  ));
      final entry = result.entry;
      if (entry != null) {
        for (final line in entry.flatten()) {
          await db.insert('journal', line.toMap(nowIso: nowIso));
        }
      }

      // إشعار الدائن يعالج قيمة الرد داخل قيده؛ لا تُسجل دفعاته ثانيةً
      // كتحصيل عميل. أما فواتير البيع فتسجل كل دفعة كقيد مستقل.
      if (type != DocType.creditNote.name && hasPayments) {
        for (final payment in paymentRows) {
          final amount = (payment['amount'] as num?)?.toDouble() ?? 0;
          if (!amount.isFinite || amount <= _eps) continue;
          final method = '${payment['method'] ?? ''}';
          final payResult = PostingPlans.planPayment(
            dateIso: '${payment['date_iso'] ?? doc.dateIso}',
            currency: doc.currency,
            sourceId: id,
            amount: amount,
            isBank: method == 'bankTransfer',
            description: 'تحصيل من ${doc.clientName} (${doc.docNumber})',
          );
          for (final line in payResult.entry?.flatten() ?? const []) {
            await db.insert('journal', line.toMap(nowIso: nowIso));
          }
        }
      }
      repairedDocs++;
    }
  }

  final summary =
      'إعادة بناء قيود $repairedDocs مستند، ترحيل $migratedQuickPayments دفعة سريعة، وحذف $removedOrphanRows قيداً يتيماً';
  if ((repairedDocs + migratedQuickPayments + removedOrphanRows) > 0 &&
      await _tableExists(db, 'audit_log')) {
    await db.insert('audit_log', {
      'entity': 'ledger',
      'entity_id': 0,
      'action': 'migrate_v10',
      'summary': 'ترحيل الإصدار 10 — $summary',
      'before_json': '',
      'after_json': '',
      'created_at': nowIso,
    });
  }
  return summary;
}

/// ترحيل v11: سياق مزامنة اختياري وoutbox محلي لفواتير فقط.
/// يبدأ الملف معطلاً، ولا تُنشأ أي تغييرات سحابية من البيانات القديمة.
Future<void> migrateToV11(DatabaseExecutor db, {required String nowIso}) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS sync_profile (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      enabled INTEGER NOT NULL DEFAULT 0 CHECK (enabled IN (0, 1)),
      needs_review INTEGER NOT NULL DEFAULT 0 CHECK (needs_review IN (0, 1)),
      tenant_id TEXT,
      user_id TEXT,
      device_id TEXT,
      consented_at TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      CHECK (
        enabled = 0 OR (
          tenant_id IS NOT NULL AND user_id IS NOT NULL AND
          device_id IS NOT NULL AND consented_at IS NOT NULL
        )
      )
    )
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS sync_entity_state (
      tenant_id TEXT NOT NULL,
      local_id INTEGER NOT NULL,
      entity_id TEXT NOT NULL,
      server_version INTEGER CHECK (server_version IS NULL OR server_version >= 0),
      last_synced_at TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      PRIMARY KEY (tenant_id, local_id),
      UNIQUE (tenant_id, entity_id),
      UNIQUE (tenant_id, local_id, entity_id)
    )
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS sync_outbox (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      tenant_id TEXT NOT NULL,
      entity_type TEXT NOT NULL DEFAULT 'invoice'
        CHECK (entity_type = 'invoice'),
      local_id INTEGER NOT NULL,
      entity_id TEXT NOT NULL,
      operation_id TEXT NOT NULL UNIQUE,
      operation TEXT NOT NULL CHECK (operation IN ('upsert', 'delete')),
      base_server_version INTEGER
        CHECK (base_server_version IS NULL OR base_server_version >= 0),
      payload_json TEXT,
      status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'in_flight', 'conflict')),
      attempt_count INTEGER NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
      next_attempt_at TEXT NOT NULL,
      last_error TEXT NOT NULL DEFAULT '',
      conflict_server_version INTEGER,
      conflict_payload_json TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      CHECK (
        (operation = 'upsert' AND payload_json IS NOT NULL) OR
        (operation = 'delete' AND payload_json IS NULL)
      ),
      FOREIGN KEY (tenant_id, local_id, entity_id)
        REFERENCES sync_entity_state (tenant_id, local_id, entity_id)
        ON DELETE CASCADE
    )
  ''');
  await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_sync_outbox_ready
      ON sync_outbox (tenant_id, status, next_attempt_at, id)
  ''');
  await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_sync_outbox_entity
      ON sync_outbox (tenant_id, entity_id, id, status)
  ''');
  await db.insert('sync_profile', {
    'id': 1,
    'enabled': 0,
    'needs_review': 0,
    'created_at': nowIso,
    'updated_at': nowIso,
  }, conflictAlgorithm: ConflictAlgorithm.ignore);
}

/// صفوف الحسابات الافتراضية للبذر — من الدليل الموحد نفسه
/// (تُبنى هنا كخرائط لأن migrations لا تستورد الواجهات).
const List<Map<String, Object?>> kDefaultAccountRows = [
  {
    'key': 'asset_root',
    'code': '1',
    'name': 'الأصول',
    'type': 'asset',
    'parent_key': null,
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'current_assets',
    'code': '1.1',
    'name': 'الأصول المتداولة',
    'type': 'asset',
    'parent_key': 'asset_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'cash',
    'code': '1.1.1',
    'name': 'الصندوق',
    'type': 'asset',
    'parent_key': 'current_assets',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'bank',
    'code': '1.1.2',
    'name': 'البنك',
    'type': 'asset',
    'parent_key': 'current_assets',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'receivable',
    'code': '1.1.3',
    'name': 'ذمم العملاء',
    'type': 'asset',
    'parent_key': 'current_assets',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'inventory',
    'code': '1.1.4',
    'name': 'المخزون',
    'type': 'asset',
    'parent_key': 'current_assets',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'vat_receivable',
    'code': '1.1.5',
    'name': 'ضريبة المدخلات (مستحقة لنا)',
    'type': 'asset',
    'parent_key': 'current_assets',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'prepaid',
    'code': '1.1.6',
    'name': 'مصروفات مقدمة',
    'type': 'asset',
    'parent_key': 'current_assets',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'fixed_assets',
    'code': '1.2',
    'name': 'الأصول الثابتة',
    'type': 'asset',
    'parent_key': 'asset_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'accum_depreciation',
    'code': '1.2.1',
    'name': 'مجمع الإهلاك',
    'type': 'asset',
    'parent_key': 'fixed_assets',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'liability_root',
    'code': '2',
    'name': 'الالتزامات',
    'type': 'liability',
    'parent_key': null,
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'payable',
    'code': '2.1',
    'name': 'ذمم الموردين',
    'type': 'liability',
    'parent_key': 'liability_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'vat_payable',
    'code': '2.2',
    'name': 'ضريبة المخرجات (مستحقة عليها)',
    'type': 'liability',
    'parent_key': 'liability_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'accrued_expenses',
    'code': '2.3',
    'name': 'مصروفات مستحقة',
    'type': 'liability',
    'parent_key': 'liability_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'loans',
    'code': '2.4',
    'name': 'القروض والسلف',
    'type': 'liability',
    'parent_key': 'liability_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'equity_root',
    'code': '3',
    'name': 'حقوق الملكية',
    'type': 'equity',
    'parent_key': null,
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'capital',
    'code': '3.1',
    'name': 'رأس المال',
    'type': 'equity',
    'parent_key': 'equity_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'retained_earnings',
    'code': '3.2',
    'name': 'الأرباح المحتجزة',
    'type': 'equity',
    'parent_key': 'equity_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'owner_draws',
    'code': '3.3',
    'name': 'المسحوبات الشخصية',
    'type': 'equity',
    'parent_key': 'equity_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'revenue_root',
    'code': '4',
    'name': 'الإيرادات',
    'type': 'revenue',
    'parent_key': null,
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'sales',
    'code': '4.1',
    'name': 'المبيعات',
    'type': 'revenue',
    'parent_key': 'revenue_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'sales_returns',
    'code': '4.2',
    'name': 'عوائد المبيعات',
    'type': 'revenue',
    'parent_key': 'revenue_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'other_revenue',
    'code': '4.3',
    'name': 'إيرادات أخرى',
    'type': 'revenue',
    'parent_key': 'revenue_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'expense_root',
    'code': '5',
    'name': 'المصروفات',
    'type': 'expense',
    'parent_key': null,
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'purchases',
    'code': '5.1',
    'name': 'المشتريات (جرد دوري)',
    'type': 'expense',
    'parent_key': 'expense_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'cogs',
    'code': '5.2',
    'name': 'تكلفة المبيعات',
    'type': 'expense',
    'parent_key': 'expense_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'expenses',
    'code': '5.3',
    'name': 'المصروفات',
    'type': 'expense',
    'parent_key': 'expense_root',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'salaries',
    'code': '5.3.1',
    'name': 'الرواتب والأجور',
    'type': 'expense',
    'parent_key': 'expenses',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'rent',
    'code': '5.3.2',
    'name': 'الإيجارات',
    'type': 'expense',
    'parent_key': 'expenses',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'utilities',
    'code': '5.3.3',
    'name': 'الكهرباء والمياه والاتصالات',
    'type': 'expense',
    'parent_key': 'expenses',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'transport',
    'code': '5.3.4',
    'name': 'النقل والشحن',
    'type': 'expense',
    'parent_key': 'expenses',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'marketing',
    'code': '5.3.5',
    'name': 'التسويق والإعلان',
    'type': 'expense',
    'parent_key': 'expenses',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'bank_fees',
    'code': '5.3.6',
    'name': 'مصاريف بنكية',
    'type': 'expense',
    'parent_key': 'expenses',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'depreciation_expense',
    'code': '5.3.7',
    'name': 'مصروف الإهلاك',
    'type': 'expense',
    'parent_key': 'expenses',
    'is_system': 1,
    'is_active': 1,
  },
  {
    'key': 'other_expense',
    'code': '5.3.9',
    'name': 'مصروفات أخرى',
    'type': 'expense',
    'parent_key': 'expenses',
    'is_system': 1,
    'is_active': 1,
  },
];

/// ربط أجزاء الملخص بفواصل عربية.
String partsCleanup(List<String> parts) =>
    parts.where((p) => p.isNotEmpty).join('، ');

/// ترحيل v12: جدول المستخدمين المحليين والصلاحيات.
/// لا بيانات قديمة تُمس — تُنشأ قاعدة فارغة جديدة فقط، ويُبذر المالك
/// من AccessSession عند أول تحميل إن كان الجدول خالياً.
Future<void> migrateToV12(DatabaseExecutor db, {required String nowIso}) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS app_users (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL CHECK (length(trim(name)) > 0),
      role TEXT NOT NULL
        CHECK (role IN ('owner', 'accountant', 'sales', 'viewer')),
      pin_hash TEXT NOT NULL DEFAULT '',
      is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
      created_at TEXT NOT NULL,
      last_active_at TEXT NOT NULL DEFAULT '',
      CHECK (role = 'owner' OR length(pin_hash) >= 0)
    )
  ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_app_users_role ON app_users (role)',
  );
  // الآنIso يُحفظ للاستخدام المستقبلي في بذر البيانات من الجلسة.
  assert(nowIso.isNotEmpty);
}

/// ترحيل v13: أعمدة ختم ZATCA المرحلة الثانية على جدول المستندات.
/// تخزن نتائج الختم المحلي (UUID وبصمة وتوقيع وختم ومفتاح عام ونص XML
/// ورمز QR) وحالة الإبلاغ للبوابة، ليبقى الختم ثابتاً بعد إعادة الفتح
/// ويظهر رمز QR الموقّع في PDF. لا قيم قديمة تُمس — الأعمدة الجديدة
/// تبدأ فارغة، وكل إضافة عمود محمية بفحص الوجود (idempotent).
Future<void> migrateToV13(DatabaseExecutor db, {required String nowIso}) async {
  const columns = <String, String>{
    'zatca_uuid': "TEXT NOT NULL DEFAULT ''",
    'zatca_qr': "TEXT NOT NULL DEFAULT ''",
    'zatca_hash': "TEXT NOT NULL DEFAULT ''",
    'zatca_signature': "TEXT NOT NULL DEFAULT ''",
    'zatca_public_key': "TEXT NOT NULL DEFAULT ''",
    'zatca_stamp': "TEXT NOT NULL DEFAULT ''",
    'zatca_xml': "TEXT NOT NULL DEFAULT ''",
    'zatca_stamped_at': "TEXT NOT NULL DEFAULT ''",
    'zatca_report_status': "TEXT NOT NULL DEFAULT ''",
    'zatca_report_at': "TEXT NOT NULL DEFAULT ''",
  };
  for (final entry in columns.entries) {
    if (!await _columnExists(db, 'invoices', entry.key)) {
      await db.execute(
        'ALTER TABLE invoices ADD COLUMN ${entry.key} ${entry.value}',
      );
    }
  }
  // الآنIso يُحفظ للاستخدام المستقبلي في توثيق الترحيل.
  assert(nowIso.isNotEmpty);
}

/// ترحيل v14: ربط المصروف بمركز التكلفة — عمود `cost_center_id` على
/// جدول `expenses`. القيمة اختيارية (فارغة = بلا مركز) والقيم القديمة
/// لا تُمس، والإضافة محمية بفحص الوجود (idempotent). القيد الدفتري
/// يحمل المركز على سطر المصروف المدين عبر PostingPlans.planExpense.
Future<void> migrateToV14(DatabaseExecutor db, {required String nowIso}) async {
  if (!await _columnExists(db, 'expenses', 'cost_center_id')) {
    await db.execute('ALTER TABLE expenses ADD COLUMN cost_center_id INTEGER');
  }
  // الآنIso يُحفظ للاستخدام المستقبلي في توثيق الترحيل.
  assert(nowIso.isNotEmpty);
}

/// ترحيل v15: كتالوج المنتجات بالصور — عمودان جديدان على جدول
/// `catalog_items`:
/// - `image_path`: مسار نسبي لصورة المنتج داخل مجلد صور التطبيق
///   (سلسلة فارغة = بلا صورة). المسار النسبي يضمن بقاء الصورة صالحة
///   عند نقل قاعدة البيانات بين الأجهزة أو استعادتها من نسخة احتياطية.
/// - `category`: تصنيف الصنف (مجوهرات/ملابس/إلكترونيات...) لتسهيل
///   التصفية والبحث في الكتالوج متعدد الأنشطة.
///
/// القواعد المحفوظة: إضافة فقط، قيم افتراضية آمنة، فحص وجود قبل
/// الإضافة (idempotent)، لا مساس بأي صف قائم.
Future<void> migrateToV15(DatabaseExecutor db, {required String nowIso}) async {
  if (!await _columnExists(db, 'catalog_items', 'image_path')) {
    await db.execute(
      "ALTER TABLE catalog_items ADD COLUMN image_path TEXT NOT NULL DEFAULT ''",
    );
  }
  if (!await _columnExists(db, 'catalog_items', 'category')) {
    await db.execute(
      "ALTER TABLE catalog_items ADD COLUMN category TEXT NOT NULL DEFAULT ''",
    );
  }
  // الآنIso يُحفظ للاستخدام المستقبلي في توثيق الترحيل.
  assert(nowIso.isNotEmpty);
}

/// ترحيل v16: عروض الدرزن — عمود `dozen_price REAL` على جدول
/// `catalog_items` (اختياري، NULL = لا سعر درزن). يتيح تسعير المنتج
/// بسعرين: للحبة وللدرزن (12 حبة). القيم القديمة لا تُمس، والإضافة
/// محمية بفحص الوجود (idempotent).
Future<void> migrateToV16(DatabaseExecutor db, {required String nowIso}) async {
  if (!await _columnExists(db, 'catalog_items', 'dozen_price')) {
    await db.execute('ALTER TABLE catalog_items ADD COLUMN dozen_price REAL');
  }
  assert(nowIso.isNotEmpty);
}

/// ترحيل v17: رقم الموديل لكتالوج الأصناف — عمود `model_number TEXT` على
/// جدول `catalog_items` (فارغ افتراضياً = صنف مستقل لا يُجمَّع). يُجمّع
/// عدة أصناف (ألوان/مقاسات لنفس الموديل) تحت رقم واحد، لاستخدامه في
/// توقع إعادة الطلب على مستوى الموديل بدل الصنف المنفرد.
///
/// القواعد المحفوظة: إضافة فقط، قيمة افتراضية آمنة (سلسلة فارغة)، فحص
/// وجود قبل الإضافة (idempotent)، لا مساس بأي صف قائم.
Future<void> migrateToV17(DatabaseExecutor db, {required String nowIso}) async {
  if (!await _columnExists(db, 'catalog_items', 'model_number')) {
    await db.execute(
      "ALTER TABLE catalog_items ADD COLUMN model_number TEXT NOT NULL DEFAULT ''",
    );
  }
  assert(nowIso.isNotEmpty);
}

/// ترحيل v18: برامج الولاء والكوبونات والتقسيط — جداول جديدة فقط لا
/// تُمسّ أي بيانات قائمة. كل جدول بقيم افتراضية آمنة والإضافة محمية
/// بفحص الوجود (idempotent).
///
/// - `loyalty_accounts`: رصيد نقاط لكل عميل (اسم فريد) — يُكتسب من
///   الفواتير ويُسترد كخصم.
/// - `loyalty_transactions`: سجل حركات النقاط (كسب/استرداد) بالسبب
///   والمستند المرجعي.
/// - `coupons`: كوبونات خصم (نسبة أو مبلغ) مدفأة الصلاحية والاستخدام.
/// - `installments`: جدولة دفعات آجلة لكل فاتورة على عدة دفعات مؤجلة.
Future<void> migrateToV18(DatabaseExecutor db, {required String nowIso}) async {
  if (!await _tableExists(db, 'loyalty_accounts')) {
    await db.execute('''
      CREATE TABLE loyalty_accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_name TEXT NOT NULL UNIQUE,
        points REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }
  if (!await _tableExists(db, 'loyalty_transactions')) {
    await db.execute('''
      CREATE TABLE loyalty_transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_name TEXT NOT NULL,
        delta REAL NOT NULL,
        reason TEXT NOT NULL DEFAULT '',
        invoice_id INTEGER,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_loyalty_tx_customer ON loyalty_transactions (customer_name)',
    );
  }
  if (!await _tableExists(db, 'coupons')) {
    await db.execute('''
      CREATE TABLE coupons (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        discount_percent REAL NOT NULL DEFAULT 0,
        discount_amount REAL NOT NULL DEFAULT 0,
        valid_from TEXT NOT NULL DEFAULT '',
        valid_until TEXT NOT NULL DEFAULT '',
        max_uses INTEGER NOT NULL DEFAULT 0,
        used_count INTEGER NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }
  if (!await _tableExists(db, 'installments')) {
    await db.execute('''
      CREATE TABLE installments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL,
        sequence INTEGER NOT NULL,
        amount REAL NOT NULL,
        due_date_iso TEXT,
        paid INTEGER NOT NULL DEFAULT 0,
        paid_date_iso TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_installments_invoice ON installments (invoice_id)',
    );
  }
  assert(nowIso.isNotEmpty);
}

/// v18 → v19: توقيع العميل على الفاتورة.
///
/// عمود `customer_signature` على جدول الفواتير يخزن اسم ملف صورة
/// التوقيع (PNG) داخل مجلد التوقيعات. الفحص قبل الإضافة يجعل
/// التشغيل المتكرر آمناً (idempotent)، والقيمة الافتراضية فارغة تعني
/// بلا توقيع — لا مساس بأي صف قائم.
Future<void> migrateToV19(DatabaseExecutor db, {required String nowIso}) async {
  if (!await _columnExists(db, 'invoices', 'customer_signature')) {
    await db.execute(
      "ALTER TABLE invoices ADD COLUMN customer_signature TEXT NOT NULL DEFAULT ''",
    );
  }
  assert(nowIso.isNotEmpty);
}

/// v19 → v20: الملاحظات الصوتية المحلية.
///
/// جدول `voice_notes` لحفظ الملاحظات المنقولة صوتياً على الجهاز
/// لكل عميل أو مستند. الإنشاء الشرطي يجعل التشغيل المتكرر آمناً،
/// والجدول جديد لا مساس بأي بيانات قائمة.
Future<void> migrateToV20(DatabaseExecutor db, {required String nowIso}) async {
  if (!await _tableExists(db, 'voice_notes')) {
    await db.execute('''
      CREATE TABLE voice_notes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ref_type TEXT NOT NULL,
        ref_key TEXT NOT NULL,
        text TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_voice_notes_ref ON voice_notes (ref_type, ref_key)',
    );
  }
  assert(nowIso.isNotEmpty);
}

/// ترحيل v20 → v21: فهارس أداء للجداول الكبيرة (بند 14 — تحسينات عالمية).
///
/// يضيف 17 فهرساً ثانوياً مفقوداً للجداول التي تنمو مع الاستخدام
/// (invoices, invoice_items, payments, journal, purchases, purchase_items,
/// stock_movements, expenses, loyalty_transactions, installments). كلها
/// `CREATE INDEX IF NOT EXISTS` فالترحيل آمن ومتكرر (idempotent).
///
/// الفهارس حرجة لأن نمط التطبيق الرئيسي هو `getAllInvoices()` الذي
/// يحمّل كل الفواتير والأصناف والدفعات ثم يرشّح في الذاكرة — بدون
/// فهارس على `updated_at` و`invoice_id+order_index` يفرز SQLite الجدول
/// كاملاً في كل استدعاء. كذلك `nextSequence` و`_invoiceNumberExistsTxn`
/// كانا يمسحان جدول الفواتير كاملاً عند كل حفظ.
///
/// لا حذف للأعمدة ولا تغيير في البنية — فقط إضافة فهارس. الفهارس
/// المركّبة الجديدة (مثل `idx_invoice_items_invoice_order`) تكمّل الفهارس
/// الأضيق الموجودة (مثل `idx_items_invoice`) ولا تُلغيها، فيختار مخطط
/// SQLite الأنسب تلقائياً.
Future<void> migrateToV21(DatabaseExecutor db, {required String nowIso}) async {
  // ===== CRITICAL: يمنع مسح الجدول كاملاً في كل حفظ/ترقيم =====
  // R1: فلترة الفواتير بالنوع (nextSequence, _invoiceNumberExistsTxn).
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_invoices_doc_type ON invoices (doc_type)',
  );
  // R2: ترتيب getAllInvoices() بـ updated_at DESC, id DESC — يُخدم من الفهرس.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_invoices_updated_at ON invoices (updated_at DESC, id DESC)',
  );
  // R3: JOIN إعادة حساب التكلفة — مسح purchase_items بـ item_key.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_purchase_items_item_key ON purchase_items (item_key)',
  );
  // R4: حذف حركات المخزون بـ kind + ref_id عند حذف/حفظ مشتريات.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_stock_kind_ref ON stock_movements (kind, ref_id)',
  );
  // R5: SUM(qty) WHERE item_key = ? AND qty > 0 AND kind = ? — نطاق فهرس محكم.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_stock_item_kind_qty ON stock_movements (item_key, kind, qty)',
  );

  // ===== HIGH: تسريع القراءات الكبيرة =====
  // R6: ترتيب invoice_items بـ (invoice_id, order_index) — يكمّل idx_items_invoice.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_invoice_items_invoice_order '
    'ON invoice_items (invoice_id, order_index)',
  );
  // R7: ترتيب payments بـ (invoice_id, date_iso, id) — يكمّل idx_payments_invoice.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_payments_invoice_date '
    'ON payments (invoice_id, date_iso, id)',
  );
  // R8: حذف القيود بـ source_id أولاً (postSale, replaceAllInvoices).
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_journal_source_id ON journal (source_id, source_type)',
  );
  // R9: تقرير ميزان المراجعة بـ (account, date_iso).
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_journal_account_date ON journal (account, date_iso)',
  );
  // R10: ترتيب المشتريات بـ (date_iso DESC, id DESC).
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_purchases_date ON purchases (date_iso DESC, id DESC)',
  );
  // R11: دمج العملاء بـ client_name.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_invoices_client_name ON invoices (client_name)',
  );
  // R12: فلترة الفواتير بالنطاق الزمني (تقارير مستقبلية).
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_invoices_date_iso ON invoices (date_iso)',
  );

  // ===== MEDIUM: تسريع عمليات متفرقة =====
  // R13: دمج الأصناف بـ type في invoice_items.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_invoice_items_type ON invoice_items (type)',
  );
  // R14: حركات الولاء بـ (customer_name, created_at DESC).
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_loyalty_tx_customer_created '
    'ON loyalty_transactions (customer_name, created_at DESC)',
  );
  // R15: أقساط بـ (invoice_id, sequence).
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_installments_invoice_seq '
    'ON installments (invoice_id, sequence)',
  );
  // R16: التحقق من استخدام المورد.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_purchases_supplier_name '
    'ON purchases (supplier_name)',
  );
  // R17: مصروفات بـ (date_iso, currency) — يكمّل idx_expenses_date.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_expenses_date_currency '
    'ON expenses (date_iso, currency)',
  );

  assert(nowIso.isNotEmpty);
}

/// الإصدار 22 (المرحلة 1 — R12): عمود is_bank في جدول المشتريات.
/// المشتريات المدفوعة بنك (تحويل/شيك) تُقيَّد دفعها على حساب البنك
/// بدلاً من الصندوق دائماً. القيمة 0 للسجلات القديمة (نقد افتراضياً).
Future<void> migrateToV22(DatabaseExecutor db, {required String nowIso}) async {
  try {
    await db.execute(
      'ALTER TABLE purchases ADD COLUMN is_bank INTEGER NOT NULL DEFAULT 0',
    );
  } catch (_) {
    // العمود موجود مسبقاً (قاعدة اختبار معزولة أُنشئت به) — تجاهل بأمان.
  }
  await db.insert('audit_log', {
    'entity': 'schema',
    'entity_id': 0,
    'action': 'migrate_v22',
    'summary': 'ترحيل الإصدار 22 — عمود is_bank للمشتريات (تقييد الدفع البنكي)',
    'before_json': '',
    'after_json': '',
    'created_at': nowIso,
  });
}

/// الإصدار 23: جدول سندات القبض (إضافة فقط، بلا مساس بالبيانات القائمة).
Future<void> migrateToV23(DatabaseExecutor db, {required String nowIso}) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS receipt_vouchers (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      number TEXT NOT NULL UNIQUE,
      date_iso TEXT NOT NULL,
      payer_name TEXT NOT NULL,
      amount REAL NOT NULL,
      currency TEXT NOT NULL DEFAULT '',
      method TEXT NOT NULL DEFAULT 'cash',
      purpose TEXT NOT NULL DEFAULT '',
      invoice_ref TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL
    )
  ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_receipt_vouchers_date '
    'ON receipt_vouchers (date_iso DESC, id DESC)',
  );
  await db.insert('audit_log', {
    'entity': 'schema',
    'entity_id': 0,
    'action': 'migrate_v23',
    'summary': 'ترحيل الإصدار 23 — جدول سندات القبض',
    'before_json': '',
    'after_json': '',
    'created_at': nowIso,
  });
}

/// الإصدار 24: جدول سندات الصرف، وإعادة وسم قيود سندات القبض بنوع مصدر مستقل
/// (كانت تحمل نوع «payment» فيتقاطع معرّفها مع معرّفات الفواتير).
Future<void> migrateToV24(DatabaseExecutor db, {required String nowIso}) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS payment_vouchers (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      number TEXT NOT NULL UNIQUE,
      date_iso TEXT NOT NULL,
      payee_name TEXT NOT NULL,
      amount REAL NOT NULL,
      currency TEXT NOT NULL DEFAULT '',
      method TEXT NOT NULL DEFAULT 'cash',
      purpose TEXT NOT NULL DEFAULT '',
      account TEXT NOT NULL DEFAULT 'expenses',
      created_at TEXT NOT NULL
    )
  ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_payment_vouchers_date '
    'ON payment_vouchers (date_iso DESC, id DESC)',
  );
  // قيود سندات القبض المستقلة فقط (وصفها يبدأ بـ «سند قبض RV-»)؛ قيود دفعات
  // الفواتير لا تُمس.
  await db.execute(
    "UPDATE journal SET source_type = 'receipt_voucher' "
    "WHERE source_type = 'payment' AND entry_group IS NOT NULL "
    "AND entry_group != '' AND entry_group IN ("
    "SELECT entry_group FROM journal WHERE source_type = 'payment' "
    "AND description LIKE 'سند قبض RV-%')",
  );
  await db.insert('audit_log', {
    'entity': 'schema',
    'entity_id': 0,
    'action': 'migrate_v24',
    'summary': 'إضافة جدول payment_vouchers وفصل نوع قيود سند القبض',
    'before_json': '',
    'after_json': '',
    'created_at': nowIso,
  });
}

/// الإصدار 25: ربط سند القبض بالفاتورة التي سُجّل عليها (لعكس الدفعة عند الحذف/التعديل).
Future<void> migrateToV25(DatabaseExecutor db, {required String nowIso}) async {
  final cols = await db.rawQuery('PRAGMA table_info(receipt_vouchers)');
  if (!cols.any((c) => c['name'] == 'invoice_id')) {
    await db.execute(
      'ALTER TABLE receipt_vouchers ADD COLUMN invoice_id INTEGER',
    );
  }
  await db.insert('audit_log', {
    'entity': 'schema',
    'entity_id': 0,
    'action': 'migrate_v25',
    'summary': 'إضافة receipt_vouchers.invoice_id',
    'before_json': '',
    'after_json': '',
    'created_at': nowIso,
  });
}

/// الإصدار 26: جدول المستندات الممسوحة (صفحات + نص + حقول + ربط بسجل).
Future<void> migrateToV26(DatabaseExecutor db, {required String nowIso}) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS scans (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      created_at TEXT NOT NULL,
      kind TEXT NOT NULL DEFAULT 'other',
      title TEXT NOT NULL DEFAULT '',
      text TEXT NOT NULL DEFAULT '',
      fields_json TEXT NOT NULL DEFAULT '{}',
      pages_json TEXT NOT NULL DEFAULT '[]',
      linked_type TEXT NOT NULL DEFAULT '',
      linked_id INTEGER
    )
  ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_scans_link ON scans (linked_type, linked_id)',
  );
  await db.insert('audit_log', {
    'entity': 'schema',
    'entity_id': 0,
    'action': 'migrate_v26',
    'summary': 'إضافة جدول scans للمستندات الممسوحة',
    'before_json': '',
    'after_json': '',
    'created_at': nowIso,
  });
}

/// v27: الديون اليدوية (قروض وسلف وديون شخصية أو تجارية خارج الفواتير) ودفعاتها.
Future<void> migrateToV27(DatabaseExecutor db, {required String nowIso}) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS debts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      direction TEXT NOT NULL DEFAULT 'owed_to_me',
      party TEXT NOT NULL,
      phone TEXT NOT NULL DEFAULT '',
      amount REAL NOT NULL,
      currency TEXT NOT NULL DEFAULT '',
      date_iso TEXT NOT NULL,
      due_iso TEXT NOT NULL DEFAULT '',
      note TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL
    )
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS debt_payments (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      debt_id INTEGER NOT NULL,
      amount REAL NOT NULL,
      date_iso TEXT NOT NULL,
      note TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL
    )
  ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_debt_payments_debt ON debt_payments (debt_id)',
  );
  await db.insert('audit_log', {
    'entity': 'schema',
    'entity_id': 0,
    'action': 'migrate_v27',
    'summary': 'إضافة جدولي الديون اليدوية ودفعاتها',
    'before_json': '',
    'after_json': '',
    'created_at': nowIso,
  });
}

/// v28: لقطات التقارير اليومية المحفوظة؛ لا ترتبط بقيود أو سجلات مالية.
Future<void> migrateToV28(DatabaseExecutor db, {required String nowIso}) async {
  final table = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'daily_reports' LIMIT 1",
  );
  final audit = await db.query(
    'audit_log',
    columns: ['id'],
    where: 'entity = ? AND action = ?',
    whereArgs: ['schema', 'migrate_v28'],
    limit: 1,
  );
  if (table.isNotEmpty && audit.isNotEmpty) return;

  await db.execute('''
    CREATE TABLE IF NOT EXISTS daily_reports (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      store_id TEXT NOT NULL,
      store_name TEXT NOT NULL DEFAULT '',
      report_date_iso TEXT NOT NULL,
      currency TEXT NOT NULL,
      currency_key TEXT NOT NULL,
      currency_decimals INTEGER NOT NULL DEFAULT 2,
      timezone_offset_minutes INTEGER NOT NULL DEFAULT 0,
      timezone_label TEXT NOT NULL DEFAULT '',
      yesterday_mode TEXT NOT NULL DEFAULT 'manual',
      yesterday_amount_minor INTEGER NOT NULL DEFAULT 0,
      yesterday_sources_json TEXT NOT NULL DEFAULT '{}',
      today_mode TEXT NOT NULL DEFAULT 'manual',
      today_amount_minor INTEGER NOT NULL DEFAULT 0,
      today_sources_json TEXT NOT NULL DEFAULT '{}',
      expenses_json TEXT NOT NULL DEFAULT '[]',
      sales_total_minor INTEGER NOT NULL DEFAULT 0,
      expenses_total_minor INTEGER NOT NULL DEFAULT 0,
      remaining_minor INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      UNIQUE(store_id, report_date_iso, currency_key)
    )
  ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_daily_reports_archive '
    'ON daily_reports (report_date_iso DESC, id DESC)',
  );
  await db.insert('audit_log', {
    'entity': 'schema',
    'entity_id': 0,
    'action': 'migrate_v28',
    'summary': 'إضافة أرشيف سندات التقارير اليومية',
    'before_json': '',
    'after_json': '',
    'created_at': nowIso,
  });
}

/// v29: حفظ معرّف منطقة المتجر مع لقطة التقرير لدعم توقيتات IANA.
/// يضيف العمود إلى قواعد v28 القائمة دون تعديل الأرشيف، والقيمة القديمة
/// `system` تبقي التقارير المنشأة سابقاً على توقيت الجهاز.
Future<void> migrateToV29(DatabaseExecutor db, {required String nowIso}) async {
  if (!await _tableExists(db, 'daily_reports')) return;
  if (!await _columnExists(db, 'daily_reports', 'timezone_id')) {
    await db.execute(
      "ALTER TABLE daily_reports ADD COLUMN timezone_id TEXT NOT NULL DEFAULT 'system'",
    );
  }
  final audit = await db.query(
    'audit_log',
    columns: ['id'],
    where: 'entity = ? AND action = ?',
    whereArgs: ['schema', 'migrate_v29'],
    limit: 1,
  );
  if (audit.isEmpty) {
    await db.insert('audit_log', {
      'entity': 'schema',
      'entity_id': 0,
      'action': 'migrate_v29',
      'summary': 'إضافة منطقة زمنية مستقلة للمتجر في لقطات التقارير اليومية',
      'before_json': '',
      'after_json': '',
      'created_at': nowIso,
    });
  }
}
