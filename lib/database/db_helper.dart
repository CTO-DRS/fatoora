import 'dart:convert';

import 'dart:io';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as sqflite_ffi;

import '../intelligence/text_utils.dart';
import '../inventory/inventory_models.dart';
import '../models/catalog_item.dart';
import '../models/customer.dart';
import '../models/expense.dart';
import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../commerce/loyalty_engine.dart';
import '../commerce/coupon_engine.dart';
import '../accounting/chart_of_accounts.dart';
import '../accounting/cost_center.dart';
import '../accounting/double_entry.dart';
import '../models/journal.dart';
import 'migrations.dart';
import '../models/payment.dart';
import '../models/payment_voucher.dart';
import '../models/receipt_voucher.dart';
import '../models/scan_record.dart';
import '../models/debt.dart';
import '../security/audit_log.dart';
import '../sync/invoice_sync_models.dart';
import '../sync/sync_id.dart';
import '../utils/formatters.dart';
import '../reports/daily_report.dart';

/// قاعدة بيانات محلية (SQLite عبر sqflite) لحفظ الفواتير وجداول الجرد
/// والرجوع إليها وتعديلها في أي وقت دون الحاجة للإنترنت.
///
/// الإصدار 4 يضيف: جدول الدفعات المتعددة، سجل العملاء، وكتالوج
/// الأصناف — مع بناء السجلين تلقائياً عند حفظ أي مستند، وترحيل
/// آمن يحافظ على كل بيانات الإصدارات السابقة.
class DbHelper {
  DbHelper._internal();

  /// الخطاف الاختباري: الشاشات تستخدم `DbHelper.instance` مباشرة، فلا
  /// يمكن اختبارها بالودجت على قاعدة معزولة إلا بتبديل المرجع مؤقتاً.
  /// لا يُضبط في كود الإنتاج إطلاقاً (المرحلة 3 — المخاطرة 26).
  static DbHelper? _instanceOverride;

  /// تبديل المرجع للاختبارات فقط — استدعِ `clearInstanceForTesting` بعد انتهاء الاختبار.
  @visibleForTesting
  static void setInstanceForTesting(DbHelper helper) =>
      _instanceOverride = helper;

  /// إعادة المرجع الافتراضي بعد الاختبار.
  @visibleForTesting
  static void clearInstanceForTesting() => _instanceOverride = null;

  /// المرجع الموحد: التخطي الاختباري إن وُجد وإلا النسخة الفعلية.
  static DbHelper get instance => _instanceOverride ?? _default;

  static final DbHelper _default = DbHelper._internal();

  /// يفتح قاعدة معزولة لاختبارات التكامل دون لمس قاعدة التطبيق الفعلية.
  static Future<DbHelper> openForTesting({String path = ':memory:'}) async {
    final helper = DbHelper._internal();
    helper._database = await helper._open(overridePath: path);
    return helper;
  }

  /// منشئ للاختبارات فقط: ينشئ نسخة DbHelper بلا قاعدة بيانات مفتوحة،
  /// بحيث يمكن للاختبار أن يفرّع فئة وهمية تُعيد كتابة `saveInvoice`/
  /// `saveExpense`/`getAllInvoices` لمراقبة سلوك `guardWrite` دون لمس
  /// قاعدة البيانات الفعلية. لا يُستخدم في كود الإنتاج.
  @visibleForTesting
  DbHelper.forStub();

  static const int _dbVersion = kDbVersion;
  static bool _windowsDatabaseFactoryInitialized = false;

  /// معرّف المتجر النشط — يحدد اسم ملف قاعدة البيانات.
  /// 'default' يستخدم `fatoora.db` الموجودة (توافق خلفي كامل).
  /// أي معرّف آخر يستخدم `fatoora_<id>.db` لعزل بيانات المتجر.
  /// يُضبط من StoreProfileService.init() عند بدء التطبيق.
  static String activeStoreId = 'default';

  /// اسم ملف قاعدة البيانات للمتجر النشط.
  static String get _dbName =>
      activeStoreId == 'default' ? 'fatoora.db' : 'fatoora_$activeStoreId.db';

  /// اسم ملف قاعدة البيانات للمتجر النشط (عام — يُستخدم في النسخ
  /// الاحتياطي لتوثيق مصدر النسخة ومنع خلط المتاجر عند الاستعادة).
  static String get activeStoreDatabaseName => _dbName;

  /// يبدّل المتجر النشط: يغلق قاعدة البيانات الحالية ويُفرّغ المخبأ
  /// بحيث يُعاد الفتح باسم الملف الجديد عند الوصول التالي. متجر
  /// 'default' يبقى على `fatoora.db`. لا ترحيل ولا فقدان بيانات.
  /// يرفض التبديل (يرمي [StateError]) إن كانت هناك عملية كتابة جارية.
  Future<void> switchStore(String storeId) async {
    if (storeId == activeStoreId) return;
    if (_activeWrites > 0) {
      throw StateError('تعذر تبديل المتجر أثناء عملية كتابة جارية');
    }
    activeStoreId = storeId;
    try {
      await _database?.close();
    } catch (_) {
      // تجاهل — الإغلاق اجتهادي.
    }
    _database = null;
  }

  // ---------- قفل عمليات الكتابة ----------
  /// عدّاد عمليات الكتابة الجارية على قاعدة البيانات. يُستخدم لمنع
  /// تبديل المتجر (وإغلاق القاعدة) أثناء كتابة غير مكتملة.
  static int _activeWrites = 0;

  /// هل توجد عملية كتابة جارية على قاعدة البيانات الآن؟
  static bool get isWriteInProgress => _activeWrites > 0;

  /// يغلّف عملية كتابة بزيادة/إنقاص العدّاد لمنع تبديل المتجر أثناءها.
  /// أي خطأ يُعيد تقليل العدّاد.
  ///
  /// R19 (المرحلة 1): التغليف مفروض داخل DbHelper نفسه — كل نقاط الكتابة
  /// العامة (المستندات، المشتريات، المصروفات، الدفتر، الحسابات، مراكز
  /// التكلفة، العملاء، الولاء، الكوبونات، التقسيط، المزامنة، الاستعادة)
  /// تفوّض إلى [guardWrite] بنمط `_<name>Raw`، فلم تعد حماية تبديل
  /// المتجر تعتمد على انضباط المستدعين.
  ///
  /// المخاطرة 20 (المرحلة 2): أي فشل حفظ يُبلّغ عنه الخطاف الثابت
  /// [writeFailureLogger] — يثبّته التطبيق على سجل الأعطال المحلي —
  /// ثم يعيد رمي الخطأ كما كان. الخطاف اختياري (null افتراضياً) حتى
  /// تبقى طبقة قاعدة البيانات بلا اعتماد على الخدمات، وفشل التسجيل
  /// نفسه ملتصق ولا يغطي الخطأ الأصلي أبداً.
  static Future<void> Function(Object error, StackTrace? stackTrace)?
  writeFailureLogger;

  Future<T> guardWrite<T>(Future<T> Function() op) async {
    _activeWrites++;
    try {
      return await op();
    } catch (error, stackTrace) {
      final logger = writeFailureLogger;
      if (logger != null) {
        try {
          await logger(error, stackTrace);
        } catch (_) {
          // تتبع الأعطال أفضل جهد — لا يغطي الخطأ الأصلي ولا يوقفه.
        }
      }
      rethrow;
    } finally {
      if (_activeWrites > 0) _activeWrites--;
    }
  }

  /// الأجهزة المكتبية (Windows/Linux/macOS) لا تملك تنفيذ sqflite الأصلي؛
  /// تستخدم FFI. لا يتغير مسار Android/iOS ولا مصنع قاعدة البيانات الخاص
  /// بإضافته. منذ بند 14: يدعم Linux وmacOS بجانب Windows.
  static void _configureWindowsDatabaseFactory() {
    // كشف المنصة المكتبية الموحد (Windows + Linux + macOS).
    final isDesktop =
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS;
    if (!isDesktop || _windowsDatabaseFactoryInitialized) {
      return;
    }
    sqflite_ffi.sqfliteFfiInit();
    databaseFactory = sqflite_ffi.databaseFactoryFfi;
    _windowsDatabaseFactoryInitialized = true;
  }

  static Future<String> _databasePath() async {
    // الأجهزة المكتبية تستخدم مجلد دعم التطبيق (مستقل عن منصة sqflite).
    final isDesktop =
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS;
    if (isDesktop) {
      final supportDirectory = await getApplicationSupportDirectory();
      final databaseDirectory = Directory(
        p.join(supportDirectory.path, 'databases'),
      );
      await databaseDirectory.create(recursive: true);
      return p.join(databaseDirectory.path, _dbName);
    }
    return p.join(await getDatabasesPath(), _dbName);
  }

  /// جداول بيانات الأعمال التي تدخل في النسخة الاحتياطية الكاملة.
  /// لا تشمل جداول SQLite الداخلية أو الفهارس والمشغلات التي يعيد التطبيق
  /// إنشاءها عند التشغيل.
  static const List<String> backupTableNames = [
    'accounts',
    'cost_centers',
    'customers',
    'catalog_items',
    'suppliers',
    'invoices',
    'daily_reports',
    'invoice_items',
    'payments',
    'recurring_templates',
    'purchases',
    'purchase_items',
    'expenses',
    'expense_learn',
    'stock_movements',
    'journal',
    'audit_log',
    // جداول v18: برامج الولاء والكوبونات والتقسيط. الجداول الأقدم من v18
    // لا تحتويها فتُعبّأ بقوائم فارغة عند الاستعادة (انظر _parseFullBackup).
    'loyalty_accounts',
    'loyalty_transactions',
    'coupons',
    'installments',
    'receipt_vouchers',
    'payment_vouchers',
    'scans',
    'debts',
    'debt_payments',
  ];

  static const List<String> _backupDeleteOrder = [
    'debt_payments',
    'debts',
    'scans',
    'receipt_vouchers',
    'payment_vouchers',
    'invoice_items',
    'payments',
    'purchase_items',
    'recurring_templates',
    'journal',
    'stock_movements',
    'expenses',
    'expense_learn',
    'audit_log',
    'loyalty_transactions',
    'installments',
    'coupons',
    'loyalty_accounts',
    'purchases',
    'invoices',
    'suppliers',
    'catalog_items',
    'customers',
    'cost_centers',
    'accounts',
    'daily_reports',
  ];

  static const List<String> _backupInsertOrder = [
    'accounts',
    'cost_centers',
    'customers',
    'catalog_items',
    'suppliers',
    'invoices',
    'purchases',
    'daily_reports',
    'invoice_items',
    'payments',
    'recurring_templates',
    'purchase_items',
    'expenses',
    'expense_learn',
    'stock_movements',
    'journal',
    'audit_log',
    'loyalty_accounts',
    'coupons',
    'loyalty_transactions',
    'installments',
    'receipt_vouchers',
    'payment_vouchers',
    'scans',
    'debts',
    'debt_payments',
  ];

  Database? _database;

  Future<Database> get database async => _database ??= await _open();

  /// قراءة جميع جداول الأعمال في معاملة قراءة واحدة لضمان اتساق اللقطة.
  Future<Map<String, List<Map<String, Object?>>>> readBackupSnapshot() async {
    final db = await database;
    return db.transaction((txn) async {
      final snapshot = <String, List<Map<String, Object?>>>{};
      for (final table in backupTableNames) {
        final rows = await txn.query(table, orderBy: 'id ASC');
        snapshot[table] = [
          for (final row in rows) Map<String, Object?>.from(row),
        ];
      }
      return snapshot;
    });
  }

  /// هل توجد سجلات أعمال فعلية؟ يستثني دليل الحسابات الذي يُنشأ تلقائياً.
  Future<bool> hasBusinessData() async {
    final db = await database;
    const tables = [
      'invoices',
      'customers',
      'catalog_items',
      'suppliers',
      'purchases',
      'expenses',
      'stock_movements',
      'recurring_templates',
      'journal',
      'audit_log',
    ];
    for (final table in tables) {
      // يكتب ترحيل المخطط سجلاً توثيقياً حتى عند إنشاء قاعدة جديدة؛ لا ينبغي
      // لهذا السجل النظامي أن يمنع معالج الإعداد من الظهور للمستخدم الجديد.
      final rows = table == 'audit_log'
          ? await db.rawQuery(
              'SELECT 1 FROM audit_log WHERE action NOT LIKE ? LIMIT 1',
              ['migrate_v%'],
            )
          : await db.rawQuery('SELECT 1 FROM $table LIMIT 1');
      if (rows.isNotEmpty) return true;
    }
    return false;
  }

  Future<Database> _open({String? overridePath}) async {
    _configureWindowsDatabaseFactory();
    final path = overridePath ?? await _databasePath();
    return openDatabase(
      path,
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE invoices (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            doc_number TEXT NOT NULL,
            doc_type TEXT NOT NULL,
            date_iso TEXT NOT NULL,
            client_name TEXT NOT NULL DEFAULT '',
            currency TEXT NOT NULL DEFAULT '',
            notes TEXT NOT NULL DEFAULT '',
            paid_amount REAL NOT NULL DEFAULT 0,
            vat_rate REAL NOT NULL DEFAULT 0,
            discount REAL NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE invoice_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            invoice_id INTEGER NOT NULL,
            order_index INTEGER NOT NULL,
            code TEXT NOT NULL DEFAULT '',
            reference TEXT NOT NULL DEFAULT '',
            type TEXT NOT NULL DEFAULT '',
            quantity REAL,
            unit_price REAL,
            notes TEXT NOT NULL DEFAULT '',
            FOREIGN KEY (invoice_id) REFERENCES invoices (id) ON DELETE CASCADE
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_items_invoice ON invoice_items (invoice_id)',
        );
        await _createV4Tables(db);
        await _createV5Tables(db);
        await _createV6Schema(db);
        await _createV7Schema(db);
        await _createV8Schema(db);
        // بذر دليل الحسابات لقاعدة جديدة من الصفر (آمن ومتكرر).
        await migrateToV9(db, nowIso: nowIso());
        await migrateToV10(db, nowIso: nowIso());
        await migrateToV11(db, nowIso: nowIso());
        await migrateToV12(db, nowIso: nowIso());
        await migrateToV13(db, nowIso: nowIso());
        await migrateToV14(db, nowIso: nowIso());
        await migrateToV15(db, nowIso: nowIso());
        await migrateToV16(db, nowIso: nowIso());
        await migrateToV17(db, nowIso: nowIso());
        await migrateToV18(db, nowIso: nowIso());
        await migrateToV19(db, nowIso: nowIso());
        await migrateToV20(db, nowIso: nowIso());
        await migrateToV21(db, nowIso: nowIso());
        await migrateToV22(db, nowIso: nowIso());
        await migrateToV23(db, nowIso: nowIso());
        await migrateToV24(db, nowIso: nowIso());
        await migrateToV25(db, nowIso: nowIso());
        await migrateToV26(db, nowIso: nowIso());
        await migrateToV27(db, nowIso: nowIso());
        await migrateToV28(db, nowIso: nowIso());
        await migrateToV29(db, nowIso: nowIso());
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        // ترقية الإصدار 1 إلى 2: إضافة عمود المبلغ المدفوع
        // دون فقدان أي بيانات قديمة.
        if (oldVersion < 2) {
          try {
            await db.execute(
              'ALTER TABLE invoices ADD COLUMN paid_amount REAL NOT NULL DEFAULT 0',
            );
          } catch (_) {
            // العمود موجود مسبقاً أو التعديل تعذر — نتجاهل بأمان.
          }
        }
        // ترقية الإصدار 2 إلى 3: أعمدة نسبة الضريبة والخصم.
        if (oldVersion < 3) {
          try {
            await db.execute(
              'ALTER TABLE invoices ADD COLUMN vat_rate REAL NOT NULL DEFAULT 0',
            );
          } catch (_) {
            // تجاهل بأمان إذا كان العمود موجوداً.
          }
          try {
            await db.execute(
              'ALTER TABLE invoices ADD COLUMN discount REAL NOT NULL DEFAULT 0',
            );
          } catch (_) {
            // تجاهل بأمان.
          }
        }
        // ترقية الإصدار 3 إلى 4: الدفعات المتعددة + سجل العملاء
        // + كتالوج الأصناف (جديد 2.0).
        if (oldVersion < 4) {
          await _createV4Tables(db);
        }
        // ترقية الإصدار 4 إلى 5: سجل التدقيق (جدول جديد فقط، بلا مساس ببيانات قائمة).
        if (oldVersion < 5) {
          await _createV5Tables(db);
        }
        // ترقية الإصدار 5 إلى 6: مرجع الإشعارات والمسودات والفواتير المتكررة.
        if (oldVersion < 6) {
          await _createV6Schema(db);
        }
        // ترقية الإصدار 6 إلى 7: الموردون والمشتريات وحركة المخزون.
        if (oldVersion < 7) {
          await _createV7Schema(db);
        }
        // ترقية الإصدار 7 إلى 8: حالة المستند، الوحدات والجملة، الصفحات،
        // المصروفات، دفتر الأستاذ، الباركود، وتوسعات العملاء والمشتريات.
        if (oldVersion < 8) {
          await _createV8Schema(db);
        }
        // ترقية الإصدار 8 إلى 9: دليل الحسابات، مراكز التكلفة، وأعمدة
        // القيود المزدوجة — مع إصلاح القيود المعكوسة/الناقصة في البيانات
        // القديمة دون فقدان أي صف (موثق في سجل التدقيق).
        if (oldVersion < 9) {
          await migrateToV9(db, nowIso: nowIso());
        }
        if (oldVersion < 10) {
          await migrateToV10(db, nowIso: nowIso());
        }
        if (oldVersion < 11) {
          await migrateToV11(db, nowIso: nowIso());
        }
        if (oldVersion < 12) {
          await migrateToV12(db, nowIso: nowIso());
        }
        if (oldVersion < 13) {
          await migrateToV13(db, nowIso: nowIso());
        }
        if (oldVersion < 14) {
          await migrateToV14(db, nowIso: nowIso());
        }
        if (oldVersion < 15) {
          await migrateToV15(db, nowIso: nowIso());
        }
        if (oldVersion < 16) {
          await migrateToV16(db, nowIso: nowIso());
        }
        if (oldVersion < 17) {
          await migrateToV17(db, nowIso: nowIso());
        }
        if (oldVersion < 18) {
          await migrateToV18(db, nowIso: nowIso());
        }
        if (oldVersion < 19) {
          await migrateToV19(db, nowIso: nowIso());
        }
        if (oldVersion < 20) {
          await migrateToV20(db, nowIso: nowIso());
        }
        if (oldVersion < 21) {
          await migrateToV21(db, nowIso: nowIso());
        }
        // ترقية الإصدار 21 إلى 22 (المرحلة 1 — R12): عمود is_bank للمشتريات
        // لتقييد الدفع البنكي على حساب البنك بدلاً من الصندوق دائماً.
        if (oldVersion < 22) {
          await migrateToV22(db, nowIso: nowIso());
        }
        // ترقية 22 إلى 23: جدول سندات القبض (جدول جديد فقط).
        if (oldVersion < 23) {
          await migrateToV23(db, nowIso: nowIso());
        }
        // ترقية 23 إلى 24: سندات الصرف + فصل نوع قيود سند القبض.
        if (oldVersion < 24) {
          await migrateToV24(db, nowIso: nowIso());
        }
        if (oldVersion < 25) {
          await migrateToV25(db, nowIso: nowIso());
        }
        if (oldVersion < 26) {
          await migrateToV26(db, nowIso: nowIso());
        }
        if (oldVersion < 27) {
          await migrateToV27(db, nowIso: nowIso());
        }
        if (oldVersion < 28) {
          await migrateToV28(db, nowIso: nowIso());
        }
        if (oldVersion < 29) {
          await migrateToV29(db, nowIso: nowIso());
        }
      },
    );
  }

  /// جداول الإصدار 5: سجل التدقيق. لا مفتاح أجنبي عمداً حتى يبقى الأثر بعد الحذف.
  static Future<void> _createV5Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS audit_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entity TEXT NOT NULL,
        entity_id INTEGER NOT NULL,
        action TEXT NOT NULL,
        summary TEXT NOT NULL DEFAULT '',
        before_json TEXT NOT NULL DEFAULT '',
        after_json TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_audit_entity ON audit_log (entity, entity_id)',
    );
  }

  /// الإصدار 8: حالة المستند، الوحدات والجملة والصفحات في الأسطر،
  /// المصروفات، دفتر الأستاذ، الباركود ومتوسط التكلفة في الكتالوج،
  /// وتوسعات العملاء وترقيم المشتريات. كل عمود جديد بقيمة افتراضية
  /// فلا تتأثر أي بيانات قائمة، ولا يُحذف أي جدول أو حقل.
  static Future<void> _createV8Schema(Database db) async {
    for (final sql in [
      // حالة سير المستند + مرجع المستند المصدر + تاريخ الاستحقاق
      "ALTER TABLE invoices ADD COLUMN doc_status TEXT NOT NULL DEFAULT ''",
      'ALTER TABLE invoices ADD COLUMN source_doc_id INTEGER',
      'ALTER TABLE invoices ADD COLUMN due_date_iso TEXT',
      // أسطر الفاتورة: وحدة، صفحة، جملة، تحويل عروض، تكلفة
      "ALTER TABLE invoice_items ADD COLUMN unit TEXT NOT NULL DEFAULT ''",
      'ALTER TABLE invoice_items ADD COLUMN page_no INTEGER NOT NULL DEFAULT 0',
      'ALTER TABLE invoice_items ADD COLUMN wholesale_qty REAL',
      "ALTER TABLE invoice_items ADD COLUMN wholesale_unit TEXT NOT NULL DEFAULT ''",
      'ALTER TABLE invoice_items ADD COLUMN wholesale_price REAL',
      'ALTER TABLE invoice_items ADD COLUMN pieces_per_pack REAL NOT NULL DEFAULT 0',
      'ALTER TABLE invoice_items ADD COLUMN retail_price REAL',
      'ALTER TABLE invoice_items ADD COLUMN converted_qty REAL NOT NULL DEFAULT 0',
      'ALTER TABLE invoice_items ADD COLUMN cost REAL',
      // ترقيم مستندات المشتريات
      "ALTER TABLE purchases ADD COLUMN doc_number TEXT NOT NULL DEFAULT ''",
      // الكتالوج: باركود، متوسط تكلفة، وحدات بيع/شراء، سعر جملة
      "ALTER TABLE catalog_items ADD COLUMN barcode TEXT NOT NULL DEFAULT ''",
      'ALTER TABLE catalog_items ADD COLUMN avg_cost REAL',
      "ALTER TABLE catalog_items ADD COLUMN sale_unit TEXT NOT NULL DEFAULT ''",
      "ALTER TABLE catalog_items ADD COLUMN purchase_unit TEXT NOT NULL DEFAULT ''",
      'ALTER TABLE catalog_items ADD COLUMN wholesale_price REAL',
      // العملاء: الرقم الضريبي، العملة المفضلة، أيام السماح، الضريبة الافتراضية
      "ALTER TABLE customers ADD COLUMN tax_number TEXT NOT NULL DEFAULT ''",
      "ALTER TABLE customers ADD COLUMN preferred_currency TEXT NOT NULL DEFAULT ''",
      'ALTER TABLE customers ADD COLUMN credit_days INTEGER NOT NULL DEFAULT 0',
      'ALTER TABLE customers ADD COLUMN default_vat REAL NOT NULL DEFAULT 0',
    ]) {
      try {
        await db.execute(sql);
      } catch (_) {
        // العمود موجود مسبقاً — نتجاهل بأمان.
      }
    }

    // جدول المصروفات.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS expenses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'أخرى',
        amount REAL NOT NULL,
        date_iso TEXT NOT NULL,
        method TEXT NOT NULL DEFAULT 'cash',
        currency TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        receipt_path TEXT NOT NULL DEFAULT '',
        ai_classified INTEGER NOT NULL DEFAULT 0,
        cost_center_id INTEGER,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_expenses_date ON expenses (date_iso)',
    );

    // جدول تعلم التصنيف: عنوان مطبع ← تصنيف مصحح من المستخدم.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS expense_learn (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title_norm TEXT NOT NULL UNIQUE,
        category TEXT NOT NULL,
        hits INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL
      )
    ''');

    // دفتر الأستاذ المالي (مهيأ للقيد المزدوج مستقبلاً).
    await db.execute('''
      CREATE TABLE IF NOT EXISTS journal (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date_iso TEXT NOT NULL,
        account TEXT NOT NULL,
        debit REAL NOT NULL DEFAULT 0,
        credit REAL NOT NULL DEFAULT 0,
        currency TEXT NOT NULL DEFAULT '',
        description TEXT NOT NULL DEFAULT '',
        source_type TEXT NOT NULL DEFAULT 'manual',
        source_id INTEGER,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_journal_date ON journal (date_iso)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_journal_source ON journal (source_type, source_id)',
    );
  }

  /// الإصدار 7: موردون، مشتريات، حركات مخزون، وأعمدة مخزون في الكتالوج.
  static Future<void> _createV7Schema(Database db) async {
    for (final sql in [
      'ALTER TABLE catalog_items ADD COLUMN min_stock REAL NOT NULL DEFAULT 0',
      'ALTER TABLE catalog_items ADD COLUMN lead_days INTEGER NOT NULL DEFAULT 0',
      'ALTER TABLE catalog_items ADD COLUMN pack_size REAL NOT NULL DEFAULT 0',
      'ALTER TABLE catalog_items ADD COLUMN last_cost REAL',
    ]) {
      try {
        await db.execute(sql);
      } catch (_) {
        // العمود موجود مسبقاً — نتجاهل بأمان.
      }
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS suppliers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        phone TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchases (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        supplier_name TEXT NOT NULL,
        date_iso TEXT NOT NULL,
        ref_number TEXT NOT NULL DEFAULT '',
        currency TEXT NOT NULL DEFAULT '',
        vat_rate REAL NOT NULL DEFAULT 0,
        paid_amount REAL NOT NULL DEFAULT 0,
        notes TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchase_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        purchase_id INTEGER NOT NULL,
        item_key TEXT NOT NULL,
        item_name TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        FOREIGN KEY (purchase_id) REFERENCES purchases (id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_purchase_items_p ON purchase_items (purchase_id)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_key TEXT NOT NULL,
        item_name TEXT NOT NULL,
        qty REAL NOT NULL,
        kind TEXT NOT NULL,
        ref_id INTEGER,
        date_iso TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_stock_item ON stock_movements (item_key)',
    );
  }

  // ---------- الموردون والمشتريات والمخزون ----------

  Future<List<SupplierRecord>> getSuppliers() async {
    final db = await database;
    final rows = await db.query('suppliers', orderBy: 'name COLLATE NOCASE');
    return rows.map(SupplierRecord.fromMap).toList();
  }

  Future<void> saveSupplier(SupplierRecord s) =>
      guardWrite(() => _saveSupplierRaw(s));

  Future<void> _saveSupplierRaw(SupplierRecord s) async {
    final db = await database;
    final now = nowIso();
    final data = {
      'name': s.name.trim(),
      'phone': s.phone,
      'address': s.address,
      'note': s.note,
      'updated_at': now,
    };
    if (s.id == null) {
      await db.insert('suppliers', {...data, 'created_at': now});
    } else {
      await db.update('suppliers', data, where: 'id = ?', whereArgs: [s.id]);
    }
  }

  /// حذف سجل مورد — لا يحذف مستندات المشتريات المرتبطة (تبقى سليمة)،
  /// لكن يرفض الحذف إن كان المورد مستخدماً في مشتريات قائمة لتفادي
  /// فقدان المرجع. يعيد true عند الحذظ و false إن كان مستخدماً.
  Future<bool> deleteSupplier(int id) =>
      guardWrite(() => _deleteSupplierRaw(id));

  Future<bool> _deleteSupplierRaw(int id) async {
    final db = await database;
    final supplierRows = await db.query(
      'suppliers',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (supplierRows.isEmpty) return false;
    final name = '${supplierRows.first['name'] ?? ''}';
    final purchases = await db.query(
      'purchases',
      columns: ['id'],
      where: 'supplier_name = ?',
      whereArgs: [name],
      limit: 1,
    );
    if (purchases.isNotEmpty) return false;
    await db.delete('suppliers', where: 'id = ?', whereArgs: [id]);
    return true;
  }

  Future<List<PurchaseDoc>> getPurchases() async {
    final db = await database;
    final rows = await db.query('purchases', orderBy: 'date_iso DESC, id DESC');
    final out = <PurchaseDoc>[];
    for (final r in rows) {
      final lines = await db.query(
        'purchase_items',
        where: 'purchase_id = ?',
        whereArgs: [r['id']],
        orderBy: 'id ASC',
      );
      out.add(
        PurchaseDoc(
          id: r['id'] as int?,
          supplierName: '${r['supplier_name'] ?? ''}',
          dateIso: '${r['date_iso'] ?? ''}',
          docNumber: '${r['doc_number'] ?? ''}',
          refNumber: '${r['ref_number'] ?? ''}',
          currency: '${r['currency'] ?? ''}',
          vatRate: (r['vat_rate'] as num?)?.toDouble() ?? 0,
          paidAmount: (r['paid_amount'] as num?)?.toDouble() ?? 0,
          isBank: (r['is_bank'] as num?)?.toInt() == 1,
          notes: '${r['notes'] ?? ''}',
          lines: [
            for (final l in lines)
              PurchaseLine(
                itemName: '${l['item_name'] ?? ''}',
                quantity: (l['quantity'] as num?)?.toDouble() ?? 0,
                unitCost: (l['unit_cost'] as num?)?.toDouble() ?? 0,
              ),
          ],
        ),
      );
    }
    return out;
  }

  /// حفظ مشتريات: الأسطر وحركات الإدخال للمخزون وسجل المورد وآخر تكلفة
  /// للصنف وسجل التدقيق كلها في معاملة واحدة.
  Future<int> savePurchase(PurchaseDoc p) =>
      guardWrite(() => _savePurchaseRaw(p));

  Future<int> _savePurchaseRaw(PurchaseDoc p) async {
    final lines = p.validLines;
    if (lines.isEmpty) {
      throw StateError('لا توجد أسطر صالحة في المشتريات');
    }
    if (!p.vatRate.isFinite || p.vatRate < 0 || p.vatRate > 100) {
      throw StateError('نسبة ضريبة المشتريات غير صالحة');
    }
    if (!p.paidAmount.isFinite ||
        p.paidAmount < 0 ||
        p.paidAmount > p.total + kBalancedEpsilon) {
      throw StateError('مبلغ السداد غير صالح أو يتجاوز إجمالي المشتريات');
    }
    for (final line in lines) {
      if (!line.quantity.isFinite ||
          line.quantity <= 0 ||
          !line.unitCost.isFinite ||
          line.unitCost < 0) {
        throw StateError('كمية أو تكلفة صنف المشتريات غير صالحة');
      }
    }
    final db = await database;
    return db.transaction((txn) async {
      final now = nowIso();
      String docNumber = p.docNumber.trim();
      if (docNumber.isEmpty) {
        var seq = await _nextPurchaseSeqTxn(txn);
        do {
          docNumber = 'PUR-${seq.toString().padLeft(4, '0')}';
          seq++;
        } while (await _purchaseNumberExistsTxn(
          txn,
          docNumber,
          excludeId: p.id,
        ));
      } else if (await _purchaseNumberExistsTxn(
        txn,
        docNumber,
        excludeId: p.id,
      )) {
        throw StateError('رقم مستند المشتريات مستخدم مسبقاً: $docNumber');
      }
      p.docNumber = docNumber;
      p.paidAmount = p.paidAmount.clamp(0, p.total).toDouble();
      final head = {
        'supplier_name': p.supplierName.trim(),
        'date_iso': p.dateIso,
        'doc_number': docNumber,
        'ref_number': p.refNumber.trim(),
        'currency': p.currency.trim(),
        'vat_rate': p.vatRate,
        'paid_amount': p.paidAmount,
        'is_bank': p.isBank ? 1 : 0,
        'notes': p.notes,
      };
      final affectedKeys = <String>{};
      int id;
      final isNew = p.id == null;
      if (isNew) {
        id = await txn.insert('purchases', {...head, 'created_at': now});
      } else {
        id = p.id!;
        final oldItems = await txn.query(
          'purchase_items',
          columns: ['item_key'],
          where: 'purchase_id = ?',
          whereArgs: [id],
        );
        affectedKeys.addAll(oldItems.map((row) => '${row['item_key'] ?? ''}'));
        final n = await txn.update(
          'purchases',
          head,
          where: 'id = ?',
          whereArgs: [id],
        );
        if (n == 0) throw StateError('Cannot update missing purchase id=$id');
        await txn.delete(
          'purchase_items',
          where: 'purchase_id = ?',
          whereArgs: [id],
        );
        await txn.delete(
          'stock_movements',
          where: "kind = 'purchase' AND ref_id = ?",
          whereArgs: [id],
        );
      }
      await txn.delete(
        'journal',
        where: 'source_type = ? AND source_id = ?',
        whereArgs: [JournalSource.purchase, id],
      );
      for (final l in lines) {
        affectedKeys.add(l.key);
        await txn.insert('purchase_items', {
          'purchase_id': id,
          'item_key': l.key,
          'item_name': l.itemName.trim(),
          'quantity': l.quantity,
          'unit_cost': l.unitCost,
        });
        await txn.insert('stock_movements', {
          'item_key': l.key,
          'item_name': l.itemName.trim(),
          'qty': l.quantity,
          'kind': 'purchase',
          'ref_id': id,
          'date_iso': p.dateIso,
          'note': p.supplierName.trim(),
          'created_at': now,
        });
        // آخر تكلفة ومتوسط التكلفة المرجّح بالكميات على سجل الصنف
        // (يُنشأ إن لم يكن موجوداً).
        final existing = await txn.query(
          'catalog_items',
          where: 'key = ?',
          whereArgs: [l.key],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('catalog_items', {
            'key': l.key,
            'name': l.itemName.trim(),
            'last_cost': l.unitCost > 0 ? l.unitCost : null,
            'avg_cost': l.unitCost > 0 ? l.unitCost : null,
            'created_at': now,
            'updated_at': now,
          });
        } else if (l.unitCost > 0) {
          final updates = <String, Object?>{
            'last_cost': l.unitCost,
            'updated_at': now,
          };
          // المتوسط المرجّح: (متوسط قديم × كمية سابقة + تكلفة × كمية جديدة) ÷ الإجمالي
          final oldAvg = (existing.first['avg_cost'] as num?)?.toDouble() ?? 0;
          final oldQty = await txn.rawQuery(
            'SELECT COALESCE(SUM(qty), 0) AS q FROM stock_movements WHERE item_key = ? AND qty > 0 AND kind = ?',
            [l.key, 'purchase'],
          );
          final prevPurchased =
              ((oldQty.first['q'] as num?)?.toDouble() ?? 0) - l.quantity;
          if (oldAvg > 0 && prevPurchased > 0) {
            final wavg =
                (oldAvg * prevPurchased + l.unitCost * l.quantity) /
                (prevPurchased + l.quantity);
            updates['avg_cost'] = wavg;
          } else {
            updates['avg_cost'] = l.unitCost;
          }
          await txn.update(
            'catalog_items',
            updates,
            where: 'key = ?',
            whereArgs: [l.key],
          );
        }
      }
      for (final key in affectedKeys) {
        await _recomputePurchaseCostsTxn(txn, key, now);
      }
      // سجل المورد تلقائياً (مقارنة بالتطبيع العربي).
      final supName = p.supplierName.trim();
      if (supName.isNotEmpty) {
        final all = await txn.query('suppliers');
        final target = normalizeArabic(supName);
        final found = all.any(
          (r) => normalizeArabic('${r['name'] ?? ''}') == target,
        );
        if (!found) {
          await txn.insert('suppliers', {
            'name': supName,
            'created_at': now,
            'updated_at': now,
          });
        }
      }
      await _audit(
        txn,
        entity: 'purchase',
        action: isNew ? 'create' : 'update',
        id: id,
        summary:
            '${isNew ? 'إنشاء' : 'تعديل'} مشتريات من $supName (${lines.length} صنف)',
        after: AuditDiff.snapshot({...head, 'items_count': lines.length}),
      );
      // قيود الدفتر (داخل المعاملة نفسها): مخزون مدين + ضريبة المدخلات
      // مدينة، مقابل صندوق دائن وذمم موردين دائنة — إصلاح 2.2.0: الكود
      // القديم كان يهمل سطر الضريبة فيفقد توازن القيد بمقدارها.
      final total = p.total;
      if (total > 0) {
        // حذف القيود القديمة أولاً عند التعديل ثم إعادة البناء المتوازن.
        await txn.delete(
          'journal',
          where: 'source_type = ? AND source_id = ?',
          whereArgs: [JournalSource.purchase, id],
        );
        final result = PostingPlans.planPurchase(
          dateIso: p.dateIso,
          currency: p.currency,
          sourceId: id,
          subtotal: p.subtotal,
          vatAmount: p.vatAmount,
          total: total,
          paidAmount: p.paidAmount.clamp(0, total).toDouble(),
          isBank: p.isBank,
          description: 'مشتريات من $supName ($docNumber)',
        );
        final entry = result.entry;
        if (entry == null) {
          throw StateError(
            'قيد مشتريات غير متوازن: ${result.errors.join('؛ ')}',
          );
        }
        for (final line in entry.flatten()) {
          await txn.insert('journal', line.toMap(nowIso: now));
        }
      }
      return id;
    });
  }

  /// التسلسل التالي لمستندات المشتريات داخل معاملة جارية.
  Future<int> _nextPurchaseSeqTxn(DatabaseExecutor txn) async {
    final rows = await txn.query('purchases', columns: ['doc_number']);
    int maxSeq = 0;
    final re = RegExp(r'(\d+)\s*$');
    for (final row in rows) {
      final m = re.firstMatch('${row['doc_number'] ?? ''}');
      final v = m == null ? null : int.tryParse(m.group(1)!);
      if (v != null && v > maxSeq) maxSeq = v;
    }
    return maxSeq + 1;
  }

  Future<bool> _purchaseNumberExistsTxn(
    DatabaseExecutor txn,
    String number, {
    int? excludeId,
  }) async {
    final rows = await txn.query('purchases', columns: ['id', 'doc_number']);
    final normalized = number.trim().toLowerCase();
    return rows.any(
      (row) =>
          row['id'] != excludeId &&
          '${row['doc_number'] ?? ''}'.trim().toLowerCase() == normalized,
    );
  }

  /// يعيد اشتقاق التكلفة من المشتريات الباقية، فلا تتراكم آثار التعديل والحذف.
  Future<void> _recomputePurchaseCostsTxn(
    DatabaseExecutor txn,
    String itemKey,
    String now,
  ) async {
    if (itemKey.isEmpty) return;
    final rows = await txn.rawQuery(
      'SELECT pi.quantity, pi.unit_cost FROM purchase_items pi '
      'JOIN purchases p ON p.id = pi.purchase_id '
      'WHERE pi.item_key = ? AND pi.quantity > 0 AND p.date_iso <= ? '
      'ORDER BY p.date_iso DESC, p.id DESC, pi.id DESC',
      [itemKey, now],
    );
    var totalQuantity = 0.0;
    var weightedCost = 0.0;
    double? lastCost;
    for (final row in rows) {
      final quantity = (row['quantity'] as num?)?.toDouble() ?? 0;
      final cost = (row['unit_cost'] as num?)?.toDouble() ?? 0;
      if (!quantity.isFinite || quantity <= 0 || !cost.isFinite || cost < 0) {
        continue;
      }
      totalQuantity += quantity;
      weightedCost += quantity * cost;
      lastCost ??= cost;
    }
    await txn.update(
      'catalog_items',
      {
        'last_cost': lastCost,
        'avg_cost': totalQuantity > 0 ? weightedCost / totalQuantity : null,
        'updated_at': now,
      },
      where: 'key = ?',
      whereArgs: [itemKey],
    );
  }

  Future<void> deletePurchase(int id) =>
      guardWrite(() => _deletePurchaseRaw(id));

  Future<void> _deletePurchaseRaw(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      final r = await txn.query(
        'purchases',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (r.isEmpty) return;
      final items = await txn.query(
        'purchase_items',
        columns: ['item_key'],
        where: 'purchase_id = ?',
        whereArgs: [id],
      );
      final affectedKeys = items
          .map((row) => '${row['item_key'] ?? ''}')
          .toSet();
      await txn.delete(
        'stock_movements',
        where: "kind = 'purchase' AND ref_id = ?",
        whereArgs: [id],
      );
      await txn.delete(
        'purchase_items',
        where: 'purchase_id = ?',
        whereArgs: [id],
      );
      await txn.delete('purchases', where: 'id = ?', whereArgs: [id]);
      await txn.delete(
        'journal',
        where: 'source_type = ? AND source_id = ?',
        whereArgs: [JournalSource.purchase, id],
      );
      for (final key in affectedKeys) {
        await _recomputePurchaseCostsTxn(txn, key, nowIso());
      }
      await _audit(
        txn,
        entity: 'purchase',
        action: 'delete',
        id: id,
        summary: 'حذف مشتريات ${r.first['supplier_name'] ?? id}',
        before: AuditDiff.snapshot(Map<String, Object?>.from(r.first)),
      );
    });
  }

  Future<List<StockMovement>> getStockMovements() async {
    final db = await database;
    final rows = await db.query('stock_movements', orderBy: 'id ASC');
    return rows.map(StockMovement.fromMap).toList();
  }

  /// تسوية جرد: يضيف حركة بالفرق لتصبح الكمية المحسوبة مساوية للعدّ الفعلي.
  Future<void> addStockAdjustment({
    required String itemKey,
    required String itemName,
    required double delta,
    String note = '',
  }) => guardWrite(
    () => _addStockAdjustmentRaw(
      itemKey: itemKey,
      itemName: itemName,
      delta: delta,
      note: note,
    ),
  );

  Future<void> _addStockAdjustmentRaw({
    required String itemKey,
    required String itemName,
    required double delta,
    String note = '',
  }) async {
    if (delta == 0 || itemKey.isEmpty) return;
    final db = await database;
    final now = nowIso();
    await db.transaction((txn) async {
      final id = await txn.insert('stock_movements', {
        'item_key': itemKey,
        'item_name': itemName,
        'qty': delta,
        'kind': 'adjust',
        'ref_id': null,
        'date_iso': now,
        'note': note,
        'created_at': now,
      });
      await _audit(
        txn,
        entity: 'stock',
        action: 'adjust',
        id: id,
        summary: 'تسوية $itemName بمقدار $delta',
      );
    });
  }

  Future<void> updateStockSettings(
    String itemKey, {
    required double minStock,
    required int leadDays,
    required double packSize,
  }) => guardWrite(
    () => _updateStockSettingsRaw(
      itemKey,
      minStock: minStock,
      leadDays: leadDays,
      packSize: packSize,
    ),
  );

  Future<void> _updateStockSettingsRaw(
    String itemKey, {
    required double minStock,
    required int leadDays,
    required double packSize,
  }) async {
    final db = await database;
    await db.update(
      'catalog_items',
      {
        'min_stock': minStock,
        'lead_days': leadDays,
        'pack_size': packSize,
        'updated_at': nowIso(),
      },
      where: 'key = ?',
      whereArgs: [itemKey],
    );
  }

  /// الإصدار 6: عمودان جديدان (بقيم افتراضية فلا تتأثر الصفوف القديمة)
  /// وجدول قوالب الفواتير المتكررة.
  static Future<void> _createV6Schema(Database db) async {
    for (final sql in [
      "ALTER TABLE invoices ADD COLUMN ref_number TEXT NOT NULL DEFAULT ''",
      'ALTER TABLE invoices ADD COLUMN is_draft INTEGER NOT NULL DEFAULT 0',
    ]) {
      try {
        await db.execute(sql);
      } catch (_) {
        // العمود موجود مسبقاً — نتجاهل بأمان.
      }
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS recurring_templates (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source_invoice_id INTEGER NOT NULL,
        frequency TEXT NOT NULL,
        next_run_iso TEXT NOT NULL,
        last_run_iso TEXT NOT NULL DEFAULT '',
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<List<Map<String, Object?>>> getRecurringTemplates() async {
    final db = await database;
    return db.query('recurring_templates', orderBy: 'id ASC');
  }

  Future<int> addRecurringTemplate({
    required int sourceInvoiceId,
    required String frequency,
    required String nextRunIso,
  }) => guardWrite(
    () => _addRecurringTemplateRaw(
      sourceInvoiceId: sourceInvoiceId,
      frequency: frequency,
      nextRunIso: nextRunIso,
    ),
  );

  Future<int> _addRecurringTemplateRaw({
    required int sourceInvoiceId,
    required String frequency,
    required String nextRunIso,
  }) async {
    final db = await database;
    return db.insert('recurring_templates', {
      'source_invoice_id': sourceInvoiceId,
      'frequency': frequency,
      'next_run_iso': nextRunIso,
      'active': 1,
      'created_at': nowIso(),
    });
  }

  Future<void> updateRecurringRun(
    int id, {
    required String nextRunIso,
    required String lastRunIso,
  }) => guardWrite(
    () => _updateRecurringRunRaw(
      id,
      nextRunIso: nextRunIso,
      lastRunIso: lastRunIso,
    ),
  );

  Future<void> _updateRecurringRunRaw(
    int id, {
    required String nextRunIso,
    required String lastRunIso,
  }) async {
    final db = await database;
    await db.update(
      'recurring_templates',
      {'next_run_iso': nextRunIso, 'last_run_iso': lastRunIso},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deactivateRecurring(int id) =>
      guardWrite(() => _deactivateRecurringRaw(id));

  Future<void> _deactivateRecurringRaw(int id) async {
    final db = await database;
    await db.update(
      'recurring_templates',
      {'active': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static Future<void> _audit(
    DatabaseExecutor ex, {
    required String action,
    required int id,
    required String summary,
    String before = '',
    String after = '',
    String entity = 'invoice',
  }) async {
    await ex.insert(
      'audit_log',
      AuditEntry(
        entity: entity,
        entityId: id,
        action: action,
        summary: summary,
        beforeJson: before,
        afterJson: after,
        createdAtIso: nowIso(),
      ).toMap(),
    );
  }

  /// سجل التدقيق (الأحدث أولاً)، ويمكن تقييده بمستند واحد.
  Future<List<AuditEntry>> getAuditLog({
    int? invoiceId,
    int limit = 200,
  }) async {
    final db = await database;
    final rows = await db.query(
      'audit_log',
      where: invoiceId == null ? null : "entity = 'invoice' AND entity_id = ?",
      whereArgs: invoiceId == null ? null : [invoiceId],
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map(AuditEntry.fromMap).toList();
  }

  /// جداول الإصدار 4 (تُنشأ مرة واحدة في التثبيت والترقية على السواء).
  static Future<void> _createV4Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL,
        amount REAL NOT NULL,
        date_iso TEXT NOT NULL,
        method TEXT NOT NULL DEFAULT 'cash',
        note TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        FOREIGN KEY (invoice_id) REFERENCES invoices (id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_payments_invoice ON payments (invoice_id)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS customers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        phone TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS catalog_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        key TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        code TEXT NOT NULL DEFAULT '',
        unit TEXT NOT NULL DEFAULT '',
        default_price REAL,
        note TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }

  // ===== سندات القبض =====

  /// رقم السند التالي (RV-0001...) بأعلى رقم موجود + 1.
  Future<String> nextReceiptNumber() async {
    final db = await database;
    final rows = await db.query('receipt_vouchers', columns: ['number']);
    var maxN = 0;
    for (final r in rows) {
      final m = RegExp(r'^RV-(\d+)$').firstMatch('${r['number']}');
      final n = m == null ? 0 : int.parse(m.group(1)!);
      if (n > maxN) maxN = n;
    }
    return 'RV-${(maxN + 1).toString().padLeft(4, '0')}';
  }

  /// المستندات الممسوحة (الأحدث أولاً)، أو المرتبطة بسجل معيّن.
  Future<List<ScanRecord>> getScans({
    String? linkedType,
    int? linkedId,
    int limit = 300,
  }) async {
    final db = await database;
    final rows = await db.query(
      'scans',
      where: linkedType == null ? null : 'linked_type = ? AND linked_id = ?',
      whereArgs: linkedType == null ? null : [linkedType, linkedId],
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map(ScanRecord.fromMap).toList();
  }

  Future<ScanRecord> saveScan(ScanRecord r) => guardWrite(() async {
    final db = await database;
    final map = r.toMap();
    int id;
    if (r.id == null) {
      id = await db.insert('scans', map);
    } else {
      await db.update('scans', map, where: 'id = ?', whereArgs: [r.id]);
      id = r.id!;
    }
    return ScanRecord.fromMap({...map, 'id': id});
  });

  Future<void> deleteScan(int id) => guardWrite(() async {
    final db = await database;
    await db.delete('scans', where: 'id = ?', whereArgs: [id]);
  });

  // ===== الديون اليدوية =====

  Future<List<Debt>> getDebts() async {
    final db = await database;
    final rows = await db.query('debts', orderBy: 'date_iso DESC, id DESC');
    final pays = await db.query(
      'debt_payments',
      orderBy: 'date_iso ASC, id ASC',
    );
    final byDebt = <int, List<DebtPayment>>{};
    for (final r in pays) {
      final p = DebtPayment.fromMap(r);
      (byDebt[p.debtId] ??= []).add(p);
    }
    return [
      for (final r in rows)
        Debt.fromMap(r)..payments.addAll(byDebt[r['id'] as int] ?? const []),
    ];
  }

  Future<Debt> saveDebt(Debt d) => guardWrite(() async {
    final errors = d.validate();
    if (errors.isNotEmpty) throw ArgumentError(errors.join('؛ '));
    final db = await database;
    final map = d.toMap();
    if (d.id == null) {
      map['created_at'] = nowIso();
      final id = await db.insert('debts', map);
      return Debt.fromMap({...map, 'id': id});
    }
    await db.update('debts', map, where: 'id = ?', whereArgs: [d.id]);
    return d;
  });

  Future<void> deleteDebt(int id) => guardWrite(() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('debt_payments', where: 'debt_id = ?', whereArgs: [id]);
      await txn.delete('debts', where: 'id = ?', whereArgs: [id]);
    });
  });

  /// يسجل دفعة على دين يدوي؛ يرفض المبلغ غير الموجب أو الأكبر من المتبقي.
  Future<void> addDebtPayment(DebtPayment p) => guardWrite(() async {
    if (!(p.amount > 0)) throw ArgumentError('المبلغ يجب أن يكون أكبر من صفر');
    if (DateTime.tryParse(p.dateIso) == null) {
      throw ArgumentError('التاريخ غير صالح');
    }
    final db = await database;
    await db.transaction((txn) async {
      final d = await txn.query(
        'debts',
        where: 'id = ?',
        whereArgs: [p.debtId],
      );
      if (d.isEmpty) throw ArgumentError('الدين غير موجود');
      final total = (d.first['amount'] as num).toDouble();
      final paidRows = await txn.rawQuery(
        'SELECT COALESCE(SUM(amount),0) AS s FROM debt_payments WHERE debt_id = ?',
        [p.debtId],
      );
      final paid = (paidRows.first['s'] as num).toDouble();
      if (p.amount > total - paid + 0.005) {
        throw ArgumentError('المبلغ أكبر من المتبقي على الدين');
      }
      await txn.insert('debt_payments', {...p.toMap(), 'created_at': nowIso()});
    });
  });

  Future<void> deleteDebtPayment(int id) => guardWrite(() async {
    final db = await database;
    await db.delete('debt_payments', where: 'id = ?', whereArgs: [id]);
  });

  Future<List<ReceiptVoucher>> getReceiptVouchers({int limit = 500}) async {
    final db = await database;
    final rows = await db.query(
      'receipt_vouchers',
      orderBy: 'date_iso DESC, id DESC',
      limit: limit,
    );
    return rows.map(ReceiptVoucher.fromMap).toList();
  }

  /// يحفظ سنداً ويقيد قيد التحصيل (مدين صندوق/بنك، دائن ذمم العملاء) في معاملة
  /// واحدة: إما يُحفظان معاً أو لا يُحفظ شيء. يرجع السند بمعرّفه.
  /// يحفظ سند القبض. عند [applyToInvoice] يُسجَّل المبلغ كدفعة على الفاتورة
  /// المطابقة لـ invoiceRef (فيتحدّث رصيد العميل وقيودها) بدل قيد السند المستقل،
  /// وإلا يبقى السند مستقلاً بقيده الخاص.
  Future<ReceiptVoucher> saveReceiptVoucher(
    ReceiptVoucher v, {
    bool applyToInvoice = false,
  }) => guardWrite(() => _saveReceiptVoucherRaw(v, applyToInvoice));

  Future<ReceiptVoucher> _saveReceiptVoucherRaw(
    ReceiptVoucher v,
    bool applyToInvoice,
  ) async {
    final errors = v.validate();
    if (errors.isNotEmpty) throw ArgumentError(errors.join('؛ '));
    final db = await database;
    final now = nowIso();
    InvoiceDoc? target;
    if (applyToInvoice) {
      final ref = v.invoiceRef.trim();
      if (ref.isEmpty) throw ArgumentError('أدخل رقم الفاتورة لتسجيل الدفعة');
      final rows = await db.query(
        'invoices',
        columns: ['id', 'doc_type'],
        where: 'LOWER(TRIM(doc_number)) = ?',
        whereArgs: [ref.toLowerCase()],
      );
      final candidates = rows.where((r) {
        final t = '${r['doc_type']}';
        return t == DocType.invoice.name || t == DocType.debitNote.name;
      }).toList();
      if (candidates.length != 1) {
        throw ArgumentError('لا توجد فاتورة بهذا الرقم: $ref');
      }
      target = await getInvoice(candidates.first['id'] as int);
      if (target == null ||
          target.isDraft ||
          target.docStatus == DocStatus.cancelled) {
        throw ArgumentError('الفاتورة مسودة أو ملغاة');
      }
      if (target.currency != v.currency) {
        throw ArgumentError(
          'عملة الفاتورة ${target.currency} تخالف عملة السند',
        );
      }
      if (v.amount > target.remaining + 0.005) {
        throw ArgumentError(
          'المبلغ يتجاوز المتبقي على الفاتورة (${target.remaining.toStringAsFixed(2)})',
        );
      }
    }
    late int id;
    await db.transaction((txn) async {
      final map = v.toMap()
        ..['created_at'] = now
        ..['invoice_id'] = target?.id;
      id = await txn.insert('receipt_vouchers', map);
      if (target != null) return; // القيد يأتي من دفعة الفاتورة.
      final plan = PostingPlans.planReceiptVoucher(
        dateIso: v.dateIso,
        currency: v.currency,
        sourceId: id,
        amount: v.amount,
        isBank: v.method == PaymentMethod.bankTransfer,
        description: 'سند قبض ${v.number} من ${v.payerName.trim()}',
      );
      final entry = plan.entry;
      if (entry == null) {
        throw StateError('قيد سند القبض غير متوازن: ${plan.errors.join('؛ ')}');
      }
      for (final line in entry.flatten()) {
        await txn.insert('journal', line.toMap(nowIso: now));
      }
    });
    if (target != null) {
      try {
        target.payments.add(
          PaymentRecord(
            amount: v.amount,
            dateIso: v.dateIso,
            method: v.method,
            note: 'سند قبض ${v.number}',
          ),
        );
        await _saveInvoiceRaw(target);
      } catch (_) {
        await db.delete('receipt_vouchers', where: 'id = ?', whereArgs: [id]);
        rethrow;
      }
    }
    return ReceiptVoucher.fromMap({
      ...v.toMap(),
      'id': id,
      'invoice_id': target?.id,
      'created_at': now,
    });
  }

  /// حذف سند قبض مع عكس أثره: قيده المستقل، أو دفعته على الفاتورة.
  Future<void> deleteReceiptVoucher(ReceiptVoucher v) =>
      guardWrite(() => _deleteReceiptVoucherRaw(v));

  Future<void> _deleteReceiptVoucherRaw(ReceiptVoucher v) async {
    final id = v.id;
    if (id == null) throw ArgumentError('سند غير محفوظ');
    final db = await database;
    final rows = await db.query(
      'receipt_vouchers',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final row = ReceiptVoucher.fromMap(rows.first);
    final invId = row.invoiceId;
    if (invId != null) {
      final inv = await getInvoice(invId);
      if (inv != null) {
        final i = inv.payments.indexWhere(
          (p) => p.note == 'سند قبض ${row.number}',
        );
        if (i >= 0) {
          inv.payments.removeAt(i);
          // بدونها يعيد الحفظ «السداد السريع» القديم كدفعة جديدة.
          inv.paidAmount = PaymentMath.total(inv.payments);
          await _saveInvoiceRaw(inv);
        }
      }
    }
    await db.transaction((txn) async {
      await txn.delete(
        'journal',
        where: 'source_type = ? AND source_id = ?',
        whereArgs: [JournalSource.receiptVoucher, id],
      );
      await txn.delete('receipt_vouchers', where: 'id = ?', whereArgs: [id]);
      await txn.insert('audit_log', {
        'entity': 'receipt_voucher',
        'entity_id': id,
        'action': 'delete',
        'summary': 'حذف سند قبض ${row.number} (${row.amount})',
        'before_json': '',
        'after_json': '',
        'created_at': nowIso(),
      });
    });
  }

  /// تعديل سند قبض بنفس رقمه: يُعكس الأثر القديم ثم يُقيَّد الجديد؛ وعند فشل
  /// الجديد يُستعاد القديم.
  Future<ReceiptVoucher> updateReceiptVoucher(
    ReceiptVoucher old,
    ReceiptVoucher edited, {
    bool applyToInvoice = false,
  }) => guardWrite(() async {
    final errors = edited.validate();
    if (errors.isNotEmpty) throw ArgumentError(errors.join('؛ '));
    await _deleteReceiptVoucherRaw(old);
    try {
      return await _saveReceiptVoucherRaw(edited, applyToInvoice);
    } catch (_) {
      await _saveReceiptVoucherRaw(old, old.invoiceId != null);
      rethrow;
    }
  });

  Future<void> deletePaymentVoucher(PaymentVoucher v) =>
      guardWrite(() => _deletePaymentVoucherRaw(v));

  Future<void> _deletePaymentVoucherRaw(PaymentVoucher v) async {
    final id = v.id;
    if (id == null) throw ArgumentError('سند غير محفوظ');
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'journal',
        where: 'source_type = ? AND source_id = ?',
        whereArgs: [JournalSource.paymentVoucher, id],
      );
      await txn.delete('payment_vouchers', where: 'id = ?', whereArgs: [id]);
      await txn.insert('audit_log', {
        'entity': 'payment_voucher',
        'entity_id': id,
        'action': 'delete',
        'summary': 'حذف سند صرف ${v.number} (${v.amount})',
        'before_json': '',
        'after_json': '',
        'created_at': nowIso(),
      });
    });
  }

  Future<PaymentVoucher> updatePaymentVoucher(
    PaymentVoucher old,
    PaymentVoucher edited,
  ) => guardWrite(() async {
    final errors = edited.validate();
    if (errors.isNotEmpty) throw ArgumentError(errors.join('؛ '));
    await _deletePaymentVoucherRaw(old);
    try {
      return await _savePaymentVoucherRaw(edited);
    } catch (_) {
      await _savePaymentVoucherRaw(old);
      rethrow;
    }
  });

  /// المستحق لمورد: غير المسدد من مشترياته ناقص سندات الصرف «سداد لمورد»
  /// باسمه (سالب = دفعة مقدّمة).
  Future<double> getSupplierPayable(String supplierName) async {
    final key = supplierName.trim().toLowerCase();
    if (key.isEmpty) return 0;
    final purchases = await getPurchases();
    var due = 0.0;
    for (final p in purchases) {
      if (p.supplierName.trim().toLowerCase() != key) continue;
      due += p.total - p.paidAmount;
    }
    final db = await database;
    final rows = await db.query(
      'payment_vouchers',
      columns: ['amount'],
      where: "account = 'payable' AND LOWER(TRIM(payee_name)) = ?",
      whereArgs: [key],
    );
    for (final r in rows) {
      due -= (r['amount'] as num?)?.toDouble() ?? 0;
    }
    return due;
  }

  // ===== سندات الصرف =====

  Future<String> nextPaymentVoucherNumber() async {
    final db = await database;
    final rows = await db.query('payment_vouchers', columns: ['number']);
    var maxN = 0;
    for (final r in rows) {
      final m = RegExp(r'^PV-(\d+)$').firstMatch('${r['number']}');
      final n = m == null ? 0 : int.parse(m.group(1)!);
      if (n > maxN) maxN = n;
    }
    return 'PV-${(maxN + 1).toString().padLeft(4, '0')}';
  }

  Future<List<PaymentVoucher>> getPaymentVouchers({int limit = 500}) async {
    final db = await database;
    final rows = await db.query(
      'payment_vouchers',
      orderBy: 'date_iso DESC, id DESC',
      limit: limit,
    );
    return rows.map(PaymentVoucher.fromMap).toList();
  }

  /// يحفظ سند صرف ويقيّده (مدين مصروفات/ذمم موردين، دائن صندوق/بنك) في معاملة.
  Future<PaymentVoucher> savePaymentVoucher(PaymentVoucher v) =>
      guardWrite(() => _savePaymentVoucherRaw(v));

  Future<PaymentVoucher> _savePaymentVoucherRaw(PaymentVoucher v) async {
    final errors = v.validate();
    if (errors.isNotEmpty) throw ArgumentError(errors.join('؛ '));
    final db = await database;
    final now = nowIso();
    late int id;
    await db.transaction((txn) async {
      final map = v.toMap()..['created_at'] = now;
      id = await txn.insert('payment_vouchers', map);
      final plan = PostingPlans.planPaymentVoucher(
        dateIso: v.dateIso,
        currency: v.currency,
        sourceId: id,
        amount: v.amount,
        isBank: v.method == PaymentMethod.bankTransfer,
        debitAccount: v.account,
        description: 'سند صرف ${v.number} إلى ${v.payeeName.trim()}',
      );
      final entry = plan.entry;
      if (entry == null) {
        throw StateError('قيد سند الصرف غير متوازن: ${plan.errors.join('؛ ')}');
      }
      for (final line in entry.flatten()) {
        await txn.insert('journal', line.toMap(nowIso: now));
      }
    });
    return PaymentVoucher.fromMap({...v.toMap(), 'id': id, 'created_at': now});
  }

  /// يولّد الرقم التسلسلي التالي لنوع المستند (مثال: 5 إذا كان آخر رقم FTR-0004).
  Future<int> nextSequence(DocType type) async {
    try {
      final db = await database;
      final rows = await db.query(
        'invoices',
        columns: ['doc_number'],
        where: 'doc_type = ?',
        whereArgs: [type.name],
      );
      int maxSeq = 0;
      final re = RegExp(r'(\d+)\s*$');
      for (final row in rows) {
        final m = re.firstMatch('${row['doc_number'] ?? ''}');
        final v = m == null ? null : int.tryParse(m.group(1)!);
        if (v != null && v > maxSeq) maxSeq = v;
      }
      return maxSeq + 1;
    } catch (_) {
      // في حال تعذر الوصول للقاعدة (مثال: بيئة الاختبار) نبدأ من 1.
      return 1;
    }
  }

  /// الرقم التسلسلي التالي لمستندات المشتريات (PUR-XXXX) — مستقل عن الفواتير.
  Future<int> nextPurchaseSequence() async {
    try {
      final db = await database;
      final rows = await db.query('purchases', columns: ['doc_number']);
      int maxSeq = 0;
      final re = RegExp(r'(\d+)\s*$');
      for (final row in rows) {
        final m = re.firstMatch('${row['doc_number'] ?? ''}');
        final v = m == null ? null : int.tryParse(m.group(1)!);
        if (v != null && v > maxSeq) maxSeq = v;
      }
      return maxSeq + 1;
    } catch (_) {
      return 1;
    }
  }

  // ---------- المصروفات ----------

  /// قائمة المصروفات (الأحدث أولاً) مع فلترة اختيارية بالفترة والعملة.
  Future<List<ExpenseRecord>> getExpenses({
    String? fromIso,
    String? toIso,
    String? currency,
  }) async {
    final db = await database;
    final where = <String>[];
    final args = <Object?>[];
    if (fromIso != null && fromIso.isNotEmpty) {
      where.add('date_iso >= ?');
      args.add(fromIso);
    }
    if (toIso != null && toIso.isNotEmpty) {
      where.add('date_iso <= ?');
      args.add(toIso);
    }
    if (currency != null && currency.isNotEmpty) {
      where.add('currency = ?');
      args.add(currency);
    }
    final rows = await db.query(
      'expenses',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: 'date_iso DESC, id DESC',
    );
    return rows.map(ExpenseRecord.fromMap).toList();
  }

  /// حفظ مصروف (إضافة أو تعديل) مع قيد الدفتر، داخل معاملة واحدة.
  Future<int> saveExpense(ExpenseRecord e) =>
      guardWrite(() => _saveExpenseRaw(e));

  Future<int> _saveExpenseRaw(ExpenseRecord e) async {
    final db = await database;
    return db.transaction((txn) async {
      final now = nowIso();
      final map = e.toMap(nowIso: now);
      int id;
      final isNew = e.id == null;
      if (isNew) {
        id = await txn.insert('expenses', map);
      } else {
        id = e.id!;
        final n = await txn.update(
          'expenses',
          map,
          where: 'id = ?',
          whereArgs: [id],
        );
        if (n == 0) throw StateError('Cannot update missing expense id=$id');
      }
      // حذف القيود القديمة المرتبطة وإعادة قيد الحركة.
      await txn.delete(
        'journal',
        where: "source_type = ? AND source_id = ?",
        whereArgs: [JournalSource.expense, id],
      );
      if (e.amount > 0) {
        // إصلاح جذري 2.2.0: الكود القديم كان يعكس الطرفين (المصروف دائن
        // والصندوق مدين) — الآن المصروف مدين والصندوق دائن كما تقتضي
        // المحاسبة، ويُبنى القيد بمحرك القيود المتوازنة فلا يُكتب غير
        // متوازن، وبيانات الإصدارات القديمة صُلحت في ترحيل v9 نفسه.
        final result = PostingPlans.planExpense(
          dateIso: e.dateIso,
          currency: e.currency,
          sourceId: id,
          amount: e.amount,
          isBank: e.method == ExpenseMethod.bankTransfer,
          description: 'مصروف: ${e.title}',
          costCenterId: e.costCenterId,
        );
        final entry = result.entry;
        if (entry == null) {
          throw StateError('قيد مصروف غير متوازن: ${result.errors.join('؛ ')}');
        }
        for (final line in entry.flatten()) {
          await txn.insert('journal', line.toMap(nowIso: now));
        }
      }
      await _audit(
        txn,
        entity: 'expense',
        action: isNew ? 'create' : 'update',
        id: id,
        summary: '${isNew ? 'إضافة' : 'تعديل'} مصروف: ${e.title} (${e.amount})',
        after: AuditDiff.snapshot(map),
      );
      return id;
    });
  }

  /// حذف مصروف مع قيوده الدفترية.
  Future<void> deleteExpense(int id) => guardWrite(() => _deleteExpenseRaw(id));

  Future<void> _deleteExpenseRaw(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      final r = await txn.query(
        'expenses',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (r.isEmpty) return;
      await txn.delete(
        'journal',
        where: 'source_type = ? AND source_id = ?',
        whereArgs: [JournalSource.expense, id],
      );
      await txn.delete('expenses', where: 'id = ?', whereArgs: [id]);
      await _audit(
        txn,
        entity: 'expense',
        action: 'delete',
        id: id,
        summary: 'حذف مصروف ${r.first['title'] ?? id}',
        before: AuditDiff.snapshot(Map<String, Object?>.from(r.first)),
      );
    });
  }

  /// التصنيف المتعلَّم: آخر تصنيف مستخدم لتصحيح عنوان مماثل.
  Future<String?> learnedExpenseCategory(String titleNorm) async {
    try {
      final db = await database;
      final rows = await db.query(
        'expense_learn',
        where: 'title_norm = ?',
        whereArgs: [titleNorm],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      return '${rows.first['category'] ?? ''}';
    } catch (_) {
      return null;
    }
  }

  /// تسجيل تصحيح التصنيف (التعلم من المستخدم) مع عدّاد التكرار.
  Future<void> learnExpenseCategory(String titleNorm, String category) =>
      guardWrite(() => _learnExpenseCategoryRaw(titleNorm, category));

  Future<void> _learnExpenseCategoryRaw(
    String titleNorm,
    String category,
  ) async {
    if (titleNorm.isEmpty || category.isEmpty) return;
    final db = await database;
    await db.execute(
      'INSERT INTO expense_learn (title_norm, category, hits, updated_at) '
      'VALUES (?, ?, 1, ?) '
      'ON CONFLICT(title_norm) DO UPDATE SET category = ?, hits = hits + 1, updated_at = ?',
      [titleNorm, category, nowIso(), category, nowIso()],
    );
  }

  // ---------- دفتر الأستاذ ----------

  // R11 (المرحلة 1): حُذفت addJournalEntry الخام التي كانت تُدخل أي سطر
  // في الدفتر بلا فحص توازن على خلاف مسارات الخطط. الكتابة في الدفتر
  // تمر حصراً عبر [postBalancedEntry] (يرفض غير المتوازن صراحةً) أو
  // خطط PostingPlans المبنية كلها على buildBalancedEntry — لا تسوية
  // صامتة أبداً.

  /// حركات الدفتر مع فلترة اختيارية بالحساب والفترة والعملة.
  Future<List<JournalEntry>> getJournal({
    String? account,
    String? fromIso,
    String? toIso,
    String? currency,
    String? sourceType,
    int? sourceId,
    int limit = 500,
  }) async {
    final db = await database;
    final where = <String>[];
    final args = <Object?>[];
    if (account != null && account.isNotEmpty) {
      where.add('account = ?');
      args.add(account);
    }
    if (fromIso != null && fromIso.isNotEmpty) {
      where.add('date_iso >= ?');
      args.add(fromIso);
    }
    if (toIso != null && toIso.isNotEmpty) {
      where.add('date_iso <= ?');
      args.add(toIso);
    }
    if (currency != null && currency.isNotEmpty) {
      where.add('currency = ?');
      args.add(currency);
    }
    if (sourceType != null && sourceType.isNotEmpty) {
      where.add('source_type = ?');
      args.add(sourceType);
    }
    if (sourceId != null) {
      where.add('source_id = ?');
      args.add(sourceId);
    }
    final rows = await db.query(
      'journal',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: 'date_iso ASC, id ASC',
      limit: limit,
    );
    return rows.map(JournalEntry.fromMap).toList();
  }

  /// قيد دفعة سداد على مستند (مدين: صندوق/بنك — دائن: ذمم العملاء).
  /// يُبنى بمحرك القيود المتوازنة ويحمل مجموعة قيد موحدة.
  Future<void> addPaymentJournal({
    required InvoiceDoc doc,
    required double amount,
    required String method,
    required String dateIso,
  }) => guardWrite(
    () => _addPaymentJournalRaw(
      doc: doc,
      amount: amount,
      method: method,
      dateIso: dateIso,
    ),
  );

  Future<void> _addPaymentJournalRaw({
    required InvoiceDoc doc,
    required double amount,
    required String method,
    required String dateIso,
  }) async {
    if (amount <= 0) return;
    final result = PostingPlans.planPayment(
      dateIso: dateIso,
      currency: doc.currency,
      sourceId: doc.id,
      amount: amount,
      isBank: method == 'bankTransfer',
      description: 'تحصيل من ${doc.clientName} (${doc.docNumber})',
    );
    final entry = result.entry;
    if (entry == null) {
      throw StateError('قيد تحصيل غير متوازن: ${result.errors.join('؛ ')}');
    }
    final db = await database;
    final now = nowIso();
    await db.transaction((txn) async {
      for (final line in entry.flatten()) {
        await txn.insert('journal', line.toMap(nowIso: now));
      }
    });
  }

  /// قيد مشتريات (مدين: مخزون + ضريبة المدخلات — دائن: ذمم الموردين/الصندوق).
  /// يُبنى بمحرك القيود المتوازنة فيستكمل سطر الضريبة الذي كان مفقوداً.
  Future<void> addPurchaseJournal({
    required PurchaseDoc purchase,
    required int purchaseId,
    bool isBank = false,
  }) => guardWrite(
    () => _addPurchaseJournalRaw(
      purchase: purchase,
      purchaseId: purchaseId,
      isBank: isBank,
    ),
  );

  Future<void> _addPurchaseJournalRaw({
    required PurchaseDoc purchase,
    required int purchaseId,
    bool isBank = false,
  }) async {
    final total = purchase.total;
    if (total <= 0) return;
    final result = PostingPlans.planPurchase(
      dateIso: purchase.dateIso,
      currency: purchase.currency,
      sourceId: purchaseId,
      subtotal: purchase.subtotal,
      vatAmount: purchase.vatAmount,
      total: total,
      paidAmount: purchase.paidAmount.clamp(0, total).toDouble(),
      isBank: isBank,
      description:
          'مشتريات من ${purchase.supplierName}'
          '${purchase.docNumber.isEmpty ? '' : ' (${purchase.docNumber})'}',
    );
    final entry = result.entry;
    if (entry == null) {
      throw StateError('قيد مشتريات غير متوازن: ${result.errors.join('؛ ')}');
    }
    final db = await database;
    final now = nowIso();
    await db.transaction((txn) async {
      for (final line in entry.flatten()) {
        await txn.insert('journal', line.toMap(nowIso: now));
      }
    });
  }

  /// كتابة قيود المبيعات والتحصيل لمستند داخل معاملة قائمة.
  ///
  /// القاعدة: قيد البيع يقيّد الذمم **بالإجمالي الكامل** (وليس المتبقي)،
  /// وكل دفعة تقيَّد قيد تحصيل مستقلاً — فيظل الرصيد صحيحاً دائماً:
  /// ذمم مدينة بالإجمالي، تُخفَّض بالتحصيلات، والنقدية تزيد بمقدارها.
  /// إعادة الحفظ تحذف قيود المستند وتعيد بناءها فلا تكرار ولا بقايا.
  Future<void> _postSaleAndPaymentsTxn(
    DatabaseExecutor txn,
    InvoiceDoc doc,
    int id,
    String now,
  ) async {
    // حذف القيود القديمة للمستند نفسه (البيع/الإشعار + التحصيل).
    final isCreditNote = doc.docType == DocType.creditNote;
    await txn.delete(
      'journal',
      where:
          'source_id = ? AND (source_type = ? OR source_type = ? '
          'OR source_type = ?)',
      whereArgs: [
        id,
        JournalSource.sale,
        JournalSource.creditNote,
        JournalSource.payment,
      ],
    );
    // الجرد والمسودات والعروض والملغاة لا تقيد؛ تُحذف قيودها القديمة أولاً.
    if (doc.docType == DocType.inventory ||
        doc.docType == DocType.quotation ||
        doc.isDraft ||
        doc.docStatus == DocStatus.cancelled) {
      return;
    }
    final grand = doc.grandTotal;
    if (grand <= kBalancedEpsilon) return;
    final cost = await _invoiceCostTxn(txn, doc.items);

    final result = isCreditNote
        ? PostingPlans.planCreditNote(
            dateIso: doc.dateIso,
            currency: doc.currency,
            sourceId: id,
            netTotal: doc.netTotal,
            vatAmount: doc.vatAmount,
            grandTotal: grand,
            refundedAmount: doc.paidAmount.clamp(0, grand).toDouble(),
            returnedCost: cost,
            description: 'إشعار دائن ${doc.docNumber} — ${doc.clientName}',
          )
        : (doc.docType == DocType.debitNote
              ? PostingPlans.planDebitNote(
                  dateIso: doc.dateIso,
                  currency: doc.currency,
                  sourceId: id,
                  netTotal: doc.netTotal,
                  vatAmount: doc.vatAmount,
                  grandTotal: grand,
                  description:
                      'إشعار مدين ${doc.docNumber} — ${doc.clientName}',
                )
              : PostingPlans.planSale(
                  dateIso: doc.dateIso,
                  currency: doc.currency,
                  sourceId: id,
                  netTotal: doc.netTotal,
                  vatAmount: doc.vatAmount,
                  grandTotal: grand,
                  costOfGoods: doc.docType == DocType.invoice ? cost : 0,
                  description: 'بيع ${doc.docNumber} — ${doc.clientName}',
                ));
    final entry = result.entry;
    if (entry == null) {
      throw StateError('قيد بيع غير متوازن: ${result.errors.join('؛ ')}');
    }
    for (final line in entry.flatten()) {
      await txn.insert('journal', line.toMap(nowIso: now));
    }

    // قيود التحصيل: كل دفعة مستقلة (صندوق/بنك مدين — ذمم دائنة).
    for (final pay in doc.payments) {
      if (pay.amount <= 0.005) continue;
      final payResult = PostingPlans.planPayment(
        dateIso: pay.dateIso.isEmpty ? doc.dateIso : pay.dateIso,
        currency: doc.currency,
        sourceId: id,
        amount: pay.amount,
        isBank: pay.method == PaymentMethod.bankTransfer,
        description:
            'تحصيل من ${doc.clientName} (${doc.docNumber})'
            '${pay.reference.isEmpty ? '' : ' — مرجع ${pay.reference}'}',
      );
      final payEntry = payResult.entry;
      if (payEntry == null) continue; // دفعة صفرية/سالبة لا تُقيَّد أصلاً.
      for (final line in payEntry.flatten()) {
        await txn.insert('journal', line.toMap(nowIso: now));
      }
    }
  }

  /// كتابة قيد مزدوج متوازن جاهز (للقيود اليدوية والتوسعات القادمة).
  /// يرفض بصراحة أي قيد غير متوازن — لا تسوية صامتة أبداً.
  Future<void> postBalancedEntry(BalancedEntry entry) =>
      guardWrite(() => _postBalancedEntryRaw(entry));

  Future<void> _postBalancedEntryRaw(BalancedEntry entry) async {
    if (!entry.isBalanced) {
      throw StateError(
        'رفض قيد غير متوازن: المدين ${entry.debitTotal.toStringAsFixed(2)} '
        'والدائن ${entry.creditTotal.toStringAsFixed(2)}',
      );
    }
    final db = await database;
    final now = nowIso();
    await db.transaction((txn) async {
      // المرحلة 2 (المخاطرة 17): قيود FK منطقية — لا سطر دفتر يحيل
      // حساباً غائباً عن الدليل أو مركز تكلفة محذوف. الفحص داخل
      // المعاملة نفسها حتى لا يمر مرجع حُذف للتو، وبديل آمن عن قيود
      // SQLite الغربية في مخطط قائم بلا ترحيل بيانات.
      await _assertFkReferences(
        txn,
        table: 'accounts',
        column: 'key',
        values: entry.lines
            .map((l) => l.account.trim())
            .where((k) => k.isNotEmpty)
            .toSet(),
        entityName: 'حسابات الدليل',
      );
      await _assertFkReferences(
        txn,
        table: 'cost_centers',
        column: 'id',
        values: entry.lines
            .map((l) => l.costCenterId)
            .whereType<int>()
            .map((id) => id.toString())
            .toSet(),
        entityName: 'مراكز التكلفة',
      );
      for (final line in entry.flatten()) {
        await txn.insert('journal', line.toMap(nowIso: now));
      }
      await _audit(
        txn,
        entity: 'ledger',
        action: 'post_entry',
        id: entry.sourceId ?? 0,
        summary:
            'قيد مزدوج ${entry.entryGroup} (${entry.lines.length} سطر): '
            'مدين ${entry.debitTotal.toStringAsFixed(2)} — '
            'دائن ${entry.creditTotal.toStringAsFixed(2)}',
        after: AuditDiff.snapshot({
          'group': entry.entryGroup,
          'currency': entry.currency,
          'lines': entry.lines.length,
        }),
      );
    });
  }

  /// فحص مرجعي منطقي (FK منطقي — المرحلة 2): يتحقق أن كل قيم [values]
  /// موجودة في العمود [column] من الجدول [table]، ويرمي [StateError]
  /// برسالة عربية صريحة عند أول نقص. يُستدعى داخل المعاملة الجارية
  /// حتى لا يُدرج مرجع لحالة حُذفت للتو، وهو بديل آمن عن قيود SQLite
  /// الغربية التي تتطلب ترحيل بيانات في مخطط قائم.
  Future<void> _assertFkReferences(
    dynamic txn, {
    required String table,
    required String column,
    required Set<String> values,
    required String entityName,
  }) async {
    if (values.isEmpty) return;
    final args = values.toList();
    final placeholders = List.filled(args.length, '?').join(',');
    final rows = await txn.query(
      table,
      columns: [column],
      where: '$column IN ($placeholders)',
      whereArgs: args,
    );
    final existing = rows.map((r) => '${r[column]}').toSet();
    final missing = values.difference(existing).toList()..sort();
    if (missing.isNotEmpty) {
      throw StateError(
        'رفض كتابة القيد — $entityName غير موجودة في $table: '
        '${missing.join('، ')}',
      );
    }
  }

  // ---------- دليل الحسابات ----------

  /// كل حسابات الدليل (النظامية المبذورة + المخصصة).
  Future<List<AccountNode>> getAccounts({bool includeInactive = false}) async {
    final db = await database;
    final rows = await db.query(
      'accounts',
      where: includeInactive ? null : 'is_active = 1',
      orderBy: 'code ASC',
    );
    final out = <AccountNode>[];
    for (final r in rows) {
      final key = '${r['key']}';
      final system = ChartOfAccountsCatalog.byKey(key);
      // الحسابات النظامية تُبنى من الدليل الموحد نفسه (مصدر الحقيقة)،
      // وحالة التفعيل من قاعدة البيانات (المستخدم قد يعطلها).
      if (system != null) {
        out.add(
          AccountNode(
            key: system.key,
            code: '${r['code']}',
            nameAr: '${r['name']}',
            type: system.type,
            normalSide: system.normalSide,
            parentKey: system.parentKey,
            isSystem: true,
            isActive: (r['is_active'] as int? ?? 1) == 1,
          ),
        );
      } else {
        out.add(
          AccountNode(
            key: key,
            code: '${r['code']}',
            nameAr: '${r['name']}',
            type: _parseAccountType('${r['type']}'),
            normalSide:
                _parseAccountType('${r['type']}') == AccountType.asset ||
                    _parseAccountType('${r['type']}') == AccountType.expense
                ? AccountNormalSide.debit
                : AccountNormalSide.credit,
            parentKey: r['parent_key'] == null ? null : '${r['parent_key']}',
            isSystem: false,
            isActive: (r['is_active'] as int? ?? 1) == 1,
          ),
        );
      }
    }
    return out;
  }

  /// إضافة حساب مخصص — يتحقق من الصحة ثم يكتب مع تدقيق.
  Future<void> addCustomAccount({
    required String code,
    required String name,
    required AccountType type,
    String? parentKey,
  }) => guardWrite(
    () => _addCustomAccountRaw(
      code: code,
      name: name,
      type: type,
      parentKey: parentKey,
    ),
  );

  Future<void> _addCustomAccountRaw({
    required String code,
    required String name,
    required AccountType type,
    String? parentKey,
  }) async {
    final errors = ChartOfAccountsCatalog.validateCustom(
      code: code,
      name: name,
      type: type,
      parentKey: parentKey,
    );
    if (errors.isNotEmpty) {
      throw StateError(errors.join('؛ '));
    }
    final db = await database;
    final now = nowIso();
    final c = code.trim();
    final key = 'custom_$c';
    // رقم الحساب فريد حتى بين النظامية والمخصصة.
    final codeTaken = await db.query(
      'accounts',
      where: 'code = ?',
      whereArgs: [c],
      limit: 1,
    );
    if (codeTaken.isNotEmpty) {
      throw StateError('رقم الحساب $c مستخدم مسبقاً');
    }
    final keyTaken = await db.query(
      'accounts',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (keyTaken.isNotEmpty) {
      throw StateError('حساب بهذا الرقم موجود مسبقاً');
    }
    await db.transaction((txn) async {
      await txn.insert('accounts', {
        'key': key,
        'code': c,
        'name': name.trim(),
        'type': type.name,
        'parent_key': (parentKey == null || parentKey.isEmpty)
            ? null
            : parentKey,
        'is_system': 0,
        'is_active': 1,
        'created_at': now,
      });
      await _audit(
        txn,
        entity: 'account',
        action: 'create',
        id: 0,
        summary: 'إضافة حساب مخصص: $c — ${name.trim()} (${type.labelAr})',
        after: AuditDiff.snapshot({
          'key': key,
          'code': c,
          'name': name.trim(),
          'type': type.name,
        }),
      );
    });
  }

  /// تعطيل/تفعيل حساب (لا حذف — التاريخ محفوظ).
  Future<void> setAccountActive(String key, {required bool active}) =>
      guardWrite(() => _setAccountActiveRaw(key, active: active));

  Future<void> _setAccountActiveRaw(String key, {required bool active}) async {
    final db = await database;
    final n = await db.update(
      'accounts',
      {'is_active': active ? 1 : 0},
      where: 'key = ?',
      whereArgs: [key],
    );
    if (n == 0) throw StateError('الحساب غير موجود: $key');
    await _audit(
      db,
      entity: 'account',
      action: active ? 'activate' : 'deactivate',
      id: 0,
      summary: '${active ? 'تفعيل' : 'تعطيل'} الحساب: $key',
    );
  }

  // ---------- مراكز التكلفة ----------

  /// كل مراكز التكلفة.
  Future<List<CostCenter>> getCostCenters({
    bool includeInactive = false,
  }) async {
    final db = await database;
    final rows = await db.query(
      'cost_centers',
      where: includeInactive ? null : 'is_active = 1',
      orderBy: 'code ASC',
    );
    return [
      for (final r in rows)
        CostCenter(
          id: r['id'] as int?,
          key: '${r['key']}',
          code: '${r['code']}',
          nameAr: '${r['name']}',
          parentId: r['parent_id'] as int?,
          isActive: (r['is_active'] as int? ?? 1) == 1,
        ),
    ];
  }

  /// إضافة مركز تكلفة جديد — الرقم فريد.
  Future<void> addCostCenter({required String code, required String name}) =>
      guardWrite(() => _addCostCenterRaw(code: code, name: name));

  Future<void> _addCostCenterRaw({
    required String code,
    required String name,
  }) async {
    final c = code.trim();
    final n = name.trim();
    final errors = <String>[];
    if (c.isEmpty) errors.add('رقم مركز التكلفة مطلوب');
    if (n.isEmpty) errors.add('اسم مركز التكلفة مطلوب');
    if (n.length > 60) errors.add('الاسم طويل جداً (الحد 60 حرفاً)');
    if (!RegExp(r'^\d+(\.\d+){0,3}$').hasMatch(c) && c.isNotEmpty) {
      errors.add('رقم المركز يجب أن يكون ترقيماً مثل 1 أو 1.2');
    }
    if (errors.isNotEmpty) throw StateError(errors.join('؛ '));
    final db = await database;
    final now = nowIso();
    final taken = await db.query(
      'cost_centers',
      where: 'code = ?',
      whereArgs: [c],
      limit: 1,
    );
    if (taken.isNotEmpty) {
      throw StateError('رقم مركز التكلفة $c مستخدم مسبقاً');
    }
    await db.transaction((txn) async {
      await txn.insert('cost_centers', {
        'key': 'cc_$c',
        'code': c,
        'name': n,
        'parent_id': null,
        'is_active': 1,
        'created_at': now,
      });
      await _audit(
        txn,
        entity: 'cost_center',
        action: 'create',
        id: 0,
        summary: 'إضافة مركز تكلفة: $c — $n',
        after: AuditDiff.snapshot({'code': c, 'name': n}),
      );
    });
  }

  /// تعطيل/تفعيل مركز تكلفة (لا حذف — الحركات المرتبطة تحفظ مرجعه).
  Future<void> setCostCenterActive(int id, {required bool active}) =>
      guardWrite(() => _setCostCenterActiveRaw(id, active: active));

  Future<void> _setCostCenterActiveRaw(int id, {required bool active}) async {
    final db = await database;
    final n = await db.update(
      'cost_centers',
      {'is_active': active ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (n == 0) throw StateError('مركز التكلفة غير موجود');
    await _audit(
      db,
      entity: 'cost_center',
      action: active ? 'activate' : 'deactivate',
      id: id,
      summary: '${active ? 'تفعيل' : 'تعطيل'} مركز التكلفة رقم $id',
    );
  }

  static AccountType _parseAccountType(String v) {
    switch (v) {
      case 'asset':
        return AccountType.asset;
      case 'liability':
        return AccountType.liability;
      case 'equity':
        return AccountType.equity;
      case 'revenue':
        return AccountType.revenue;
      case 'expense':
        return AccountType.expense;
      default:
        return AccountType.asset;
    }
  }

  // ---------- قراءة المستندات ----------

  /// كل المستندات مع أصنافها ودفعاتها (مرتبة من الأحدث تعديلاً).
  Future<List<InvoiceDoc>> getAllInvoices() async {
    final db = await database;
    final docRows = await db.query(
      'invoices',
      orderBy: 'updated_at DESC, id DESC',
    );
    if (docRows.isEmpty) return [];
    final itemRows = await db.query(
      'invoice_items',
      orderBy: 'invoice_id, order_index',
    );
    final paymentRows = await db.query(
      'payments',
      orderBy: 'invoice_id, date_iso, id',
    );
    final Map<int, List<InvoiceItem>> itemsByDoc = {};
    for (final row in itemRows) {
      final invoiceId = row['invoice_id'] as int;
      (itemsByDoc[invoiceId] ??= []).add(InvoiceItem.fromMap(row));
    }
    final Map<int, List<PaymentRecord>> paymentsByDoc = {};
    for (final row in paymentRows) {
      final invoiceId = row['invoice_id'] as int;
      (paymentsByDoc[invoiceId] ??= []).add(PaymentRecord.fromMap(row));
    }
    return [
      for (final row in docRows)
        InvoiceDoc.fromMap(row, itemsByDoc[row['id'] as int] ?? <InvoiceItem>[])
          ..payments.addAll(paymentsByDoc[row['id'] as int] ?? const []),
    ];
  }

  // ---------- لقطات التقارير اليومية ----------

  /// أرشيف المتجر النشط فقط؛ كل تقرير مستقل عن سجلاته المالية المصدرية.
  Future<List<DailyReport>> getDailyReports() async {
    final db = await database;
    final rows = await db.query(
      'daily_reports',
      where: 'store_id = ?',
      whereArgs: [activeStoreId],
      orderBy: 'report_date_iso DESC, id DESC',
    );
    return rows
        .map((row) => DailyReport.fromMap(Map<String, Object?>.from(row)))
        .toList(growable: false);
  }

  Future<DailyReport?> getDailyReport(int id) async {
    final db = await database;
    final rows = await db.query(
      'daily_reports',
      where: 'id = ? AND store_id = ?',
      whereArgs: [id, activeStoreId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DailyReport.fromMap(Map<String, Object?>.from(rows.first));
  }

  Future<DailyReport?> getDailyReportByScope({
    required String reportDateIso,
    required String currencyKey,
  }) async {
    final db = await database;
    final rows = await db.query(
      'daily_reports',
      where: 'store_id = ? AND report_date_iso = ? AND currency_key = ?',
      whereArgs: [activeStoreId, reportDateIso, currencyKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DailyReport.fromMap(Map<String, Object?>.from(rows.first));
  }

  /// حفظ لقطة التقرير داخل قاعدة المتجر الحالية فقط، بلا أي قيد مالي.
  /// يمنع تكرار سند للمتجر/التاريخ/العملة في طبقة التطبيق وقيد SQLite.
  Future<int> saveDailyReport(DailyReport report) => guardWrite(() async {
    report.validate();
    if (report.storeId != activeStoreId) {
      throw StateError('لا يمكن حفظ سند لمتجر غير نشط');
    }
    final db = await database;
    return db.transaction((txn) async {
      final scopeWhere = <String>[
        'store_id = ?',
        'report_date_iso = ?',
        'currency_key = ?',
      ];
      final scopeArgs = <Object?>[
        report.storeId,
        report.reportDateIso,
        report.currencyKey,
      ];
      if (report.id != null) {
        scopeWhere.add('id != ?');
        scopeArgs.add(report.id);
      }
      final conflict = await txn.query(
        'daily_reports',
        columns: ['id'],
        where: scopeWhere.join(' AND '),
        whereArgs: scopeArgs,
        limit: 1,
      );
      if (conflict.isNotEmpty) {
        throw StateError('يوجد سند محفوظ لهذا التاريخ والعملة في هذا المتجر');
      }

      final now = nowIso();
      final values = report.toMap(nowIso: now);
      if (report.id == null) return txn.insert('daily_reports', values);

      final current = await txn.query(
        'daily_reports',
        columns: ['created_at'],
        where: 'id = ? AND store_id = ?',
        whereArgs: [report.id, report.storeId],
        limit: 1,
      );
      if (current.isEmpty) throw StateError('السند المطلوب تحديثه غير موجود');
      values
        ..remove('id')
        ..['created_at'] = current.first['created_at'];
      await txn.update(
        'daily_reports',
        values,
        where: 'id = ? AND store_id = ?',
        whereArgs: [report.id, report.storeId],
      );
      return report.id!;
    });
  });

  // ---------- قراءة مجهزة بصفحات (المرحلة 1 — R6) ----------
  // بدل تحميل كل المستندات وأصنافها ودفعاتها في الذاكرة عند كل دورة،
  // تُخدم القوائم من القاعدة بصفحات مفهرسة: فهرس doc_type (v21) للفلترة
  // وidx_invoices_updated_at للترتيب، وأصناف/دفعات الصفحة فقط بـ IN (?).

  /// صفحة مستندات بفلترة اختيارية (النوع/البحث/المختومة/الفترة).
  ///
  /// [search] يبحث في رقم المستند واسم العميل (يُمرَّر منزوع الحواف).
  /// [stampedOnly] المستندات المختومة بختم ZATCA المرحلة الثانية فقط.
  /// [limit]/[offset] ترقيم صفحات صريح — الحد الافتراضي 50.
  Future<List<InvoiceDoc>> getInvoicesPage({
    DocType? docType,
    String? search,
    bool stampedOnly = false,
    String? fromIso,
    String? toIso,
    int limit = 50,
    int offset = 0,
  }) async {
    final db = await database;
    final where = <String>[];
    final args = <Object?>[];
    if (docType != null) {
      where.add('doc_type = ?');
      args.add(docType.name);
    }
    if (stampedOnly) {
      where.add("zatca_qr != '' AND zatca_uuid != ''");
    }
    if (fromIso != null && fromIso.isNotEmpty) {
      where.add('date_iso >= ?');
      args.add(fromIso);
    }
    if (toIso != null && toIso.isNotEmpty) {
      where.add('date_iso <= ?');
      args.add(toIso);
    }
    final term = search?.trim().toLowerCase() ?? '';
    if (term.isNotEmpty) {
      final like = '%$term%';
      where.add(
        '(LOWER(TRIM(doc_number)) LIKE ? OR LOWER(client_name) LIKE ?)',
      );
      args
        ..add(like)
        ..add(like);
    }
    final w = where.isEmpty ? null : where.join(' AND ');
    final docRows = await db.query(
      'invoices',
      where: w,
      whereArgs: where.isEmpty ? null : args,
      orderBy: 'updated_at DESC, id DESC',
      limit: limit,
      offset: offset,
    );
    if (docRows.isEmpty) return [];
    final ids = docRows.map((r) => r['id'] as int).toList();
    final placeholders = List.filled(ids.length, '?').join(',');
    final itemRows = await db.query(
      'invoice_items',
      where: 'invoice_id IN ($placeholders)',
      whereArgs: ids,
      orderBy: 'invoice_id, order_index',
    );
    final paymentRows = await db.query(
      'payments',
      where: 'invoice_id IN ($placeholders)',
      whereArgs: ids,
      orderBy: 'invoice_id, date_iso, id',
    );
    final itemsByDoc = <int, List<InvoiceItem>>{};
    for (final row in itemRows) {
      final invoiceId = row['invoice_id'] as int;
      (itemsByDoc[invoiceId] ??= []).add(InvoiceItem.fromMap(row));
    }
    final paymentsByDoc = <int, List<PaymentRecord>>{};
    for (final row in paymentRows) {
      final invoiceId = row['invoice_id'] as int;
      (paymentsByDoc[invoiceId] ??= []).add(PaymentRecord.fromMap(row));
    }
    return [
      for (final row in docRows)
        InvoiceDoc.fromMap(row, itemsByDoc[row['id'] as int] ?? <InvoiceItem>[])
          ..payments.addAll(paymentsByDoc[row['id'] as int] ?? const []),
    ];
  }

  /// عدد المستندات المطابقة لنفس فلترة [getInvoicesPage] — لإجماليات
  /// الترقيم دون جلب الصفوف.
  Future<int> countInvoices({
    DocType? docType,
    String? search,
    bool stampedOnly = false,
    String? fromIso,
    String? toIso,
  }) async {
    final db = await database;
    final where = <String>[];
    final args = <Object?>[];
    if (docType != null) {
      where.add('doc_type = ?');
      args.add(docType.name);
    }
    if (stampedOnly) {
      where.add("zatca_qr != '' AND zatca_uuid != ''");
    }
    if (fromIso != null && fromIso.isNotEmpty) {
      where.add('date_iso >= ?');
      args.add(fromIso);
    }
    if (toIso != null && toIso.isNotEmpty) {
      where.add('date_iso <= ?');
      args.add(toIso);
    }
    final term = search?.trim().toLowerCase() ?? '';
    if (term.isNotEmpty) {
      final like = '%$term%';
      where.add(
        '(LOWER(TRIM(doc_number)) LIKE ? OR LOWER(client_name) LIKE ?)',
      );
      args
        ..add(like)
        ..add(like);
    }
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM invoices'
      '${where.isEmpty ? '' : ' WHERE ${where.join(' AND ')}'}',
      where.isEmpty ? null : args,
    );
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  /// أرقام المستندات فقط (عمود واحد) — للمطابقة وتفادي التكرار
  /// (وضع التدريب مثلاً) دون تحميل المستندات الكاملة بأصنافها.
  Future<List<String>> getInvoiceDocNumbers() async {
    final db = await database;
    final rows = await db.query('invoices', columns: ['doc_number']);
    return [for (final r in rows) '${r['doc_number'] ?? ''}'];
  }

  /// مستند واحد كامل (رأس + أصناف + دفعات).
  Future<InvoiceDoc?> getInvoice(int id) async {
    final db = await database;
    final rows = await db.query(
      'invoices',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final itemRows = await db.query(
      'invoice_items',
      where: 'invoice_id = ?',
      whereArgs: [id],
      orderBy: 'order_index',
    );
    final paymentRows = await db.query(
      'payments',
      where: 'invoice_id = ?',
      whereArgs: [id],
      orderBy: 'date_iso, id',
    );
    return InvoiceDoc.fromMap(
      rows.first,
      [for (final r in itemRows) InvoiceItem.fromMap(r)],
    )..payments.addAll([for (final r in paymentRows) PaymentRecord.fromMap(r)]);
  }

  // ---------- حفظ المستندات ----------

  void _normalizeInvoicePayments(InvoiceDoc doc) {
    if (!doc.paidAmount.isFinite || doc.paidAmount < 0) {
      throw StateError('مبلغ السداد غير صالح');
    }
    for (final payment in doc.payments) {
      if (!payment.amount.isFinite || payment.amount < 0) {
        throw StateError('مبلغ إحدى الدفعات غير صالح');
      }
    }
    if (doc.docStatus == DocStatus.cancelled) {
      if (doc.paidAmount > 0 ||
          doc.payments.any((payment) => payment.amount > 0)) {
        throw StateError(
          'لا يمكن إلغاء مستند مسدد قبل تسجيل الإشعار الدائن/رد المبلغ',
        );
      }
      doc.payments.clear();
      doc.paidAmount = 0;
      return;
    }
    if (doc.docType == DocType.creditNote) {
      if (doc.payments.isNotEmpty) {
        doc.paidAmount = PaymentMath.total(doc.payments);
        doc.payments.clear();
      }
    } else if (doc.docType == DocType.inventory ||
        doc.docType == DocType.quotation ||
        doc.isDraft) {
      doc.payments.clear();
      doc.paidAmount = 0;
    } else if (doc.payments.isNotEmpty) {
      doc.payments.removeWhere((payment) => payment.amount <= 0);
      doc.paidAmount = PaymentMath.total(doc.payments);
    } else if (doc.paidAmount > 0) {
      // حقل السداد السريع القديم يصبح دفعة نقدية صريحة قابلة للتسوية.
      doc.payments.add(
        PaymentRecord(
          amount: doc.paidAmount,
          dateIso: doc.dateIso,
          method: PaymentMethod.cash,
          note: 'سداد سريع',
        ),
      );
    }
    if (!doc.paidAmount.isFinite || doc.paidAmount > doc.grandTotal) {
      throw StateError('مبلغ السداد يتجاوز إجمالي المستند');
    }
  }

  Future<bool> _invoiceNumberExistsTxn(
    DatabaseExecutor txn,
    DocType type,
    String number, {
    int? excludeId,
  }) async {
    final normalized = number.trim().toLowerCase();
    // R10 (المرحلة 1): فحص التفرد باستعلام SQL مفهرس على doc_type (فهرس
    // الإصدار 21) بدل تحميل كل صفوف النوع ومسحها يدوياً في Dart — كان
    // O(N) صفّاً عند كل حفظ، والآن يعيد من البوابة أول تطابق فقط.
    final where = StringBuffer('doc_type = ? AND LOWER(TRIM(doc_number)) = ?');
    final args = <Object?>[type.name, normalized];
    if (excludeId != null) {
      where.write(' AND id != ?');
      args.add(excludeId);
    }
    final rows = await txn.query(
      'invoices',
      columns: ['id'],
      where: where.toString(),
      whereArgs: args,
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<String> _nextInvoiceNumberTxn(
    DatabaseExecutor txn,
    DocType type, {
    int? excludeId,
  }) async {
    final rows = await txn.query(
      'invoices',
      columns: ['id', 'doc_number'],
      where: 'doc_type = ?',
      whereArgs: [type.name],
    );
    final re = RegExp(r'(\d+)\s*$');
    var maxSequence = 0;
    for (final row in rows) {
      if (row['id'] == excludeId) continue;
      final match = re.firstMatch('${row['doc_number'] ?? ''}');
      final value = match == null ? null : int.tryParse(match.group(1)!);
      if (value != null && value > maxSequence) maxSequence = value;
    }
    var sequence = maxSequence + 1;
    while (true) {
      final number = '${type.prefix}-${sequence.toString().padLeft(4, '0')}';
      if (!await _invoiceNumberExistsTxn(
        txn,
        type,
        number,
        excludeId: excludeId,
      )) {
        return number;
      }
      sequence++;
    }
  }

  Future<double> _invoiceCostTxn(
    DatabaseExecutor txn,
    List<InvoiceItem> items,
  ) async {
    var total = 0.0;
    for (final item in items) {
      final quantity = item.quantity ?? item.wholesaleQty ?? 0;
      if (!quantity.isFinite || quantity <= 0) continue;
      double? unitCost = item.cost;
      if (unitCost == null || !unitCost.isFinite || unitCost < 0) {
        final key = stockKeyFor(name: item.type, code: item.code);
        if (key.isNotEmpty) {
          final rows = await txn.query(
            'catalog_items',
            columns: ['avg_cost'],
            where: 'key = ?',
            whereArgs: [key],
            limit: 1,
          );
          unitCost = rows.isEmpty
              ? null
              : (rows.first['avg_cost'] as num?)?.toDouble();
        }
      }
      if (unitCost != null && unitCost.isFinite && unitCost >= 0) {
        total += unitCost * quantity;
      }
    }
    return total.isFinite ? total : 0;
  }

  /// حفظ مستند (إضافة أو تعديل) مع كل أصنافه ودفعاته داخل معاملة
  /// واحدة، وبناء سجل العميل وكتالوج أصنافه تلقائياً.
  Future<int> saveInvoice(InvoiceDoc doc) =>
      guardWrite(() => _saveInvoiceRaw(doc));

  Future<int> _saveInvoiceRaw(InvoiceDoc doc) async {
    final db = await database;
    return db.transaction((txn) async {
      final now = nowIso();
      _normalizeInvoicePayments(doc);
      if (doc.docNumber.trim().isEmpty) {
        doc.docNumber = await _nextInvoiceNumberTxn(
          txn,
          doc.docType,
          excludeId: doc.id,
        );
      } else if (await _invoiceNumberExistsTxn(
        txn,
        doc.docType,
        doc.docNumber,
        excludeId: doc.id,
      )) {
        throw StateError('رقم المستند مستخدم مسبقاً: ${doc.docNumber}');
      }
      final map = doc.toMap(nowIso: now);
      Map<String, Object?>? beforeRow;
      if (doc.id != null) {
        final r = await txn.query(
          'invoices',
          where: 'id = ?',
          whereArgs: [doc.id],
          limit: 1,
        );
        if (r.isNotEmpty) beforeRow = Map<String, Object?>.from(r.first);
      }
      int id;
      if (doc.id == null) {
        id = await txn.insert('invoices', map);
      } else {
        id = doc.id!;
        final updated = await txn.update(
          'invoices',
          map,
          where: 'id = ?',
          whereArgs: [id],
        );
        if (updated == 0) {
          throw StateError('Cannot update missing invoice id=$id');
        }
      }
      doc.id = id;
      await txn.delete(
        'invoice_items',
        where: 'invoice_id = ?',
        whereArgs: [id],
      );
      final kept = doc.items.where((e) => !e.isEmpty).toList();
      for (var i = 0; i < kept.length; i++) {
        await txn.insert(
          'invoice_items',
          kept[i].toMap(invoiceId: id, orderIndex: i),
        );
      }
      await txn.delete('payments', where: 'invoice_id = ?', whereArgs: [id]);
      for (final pay in doc.payments) {
        if (pay.amount <= 0) continue;
        await txn.insert('payments', pay.toMap(invoiceId: id));
      }
      await _upsertCustomerTxn(txn, doc, now);
      await _upsertCatalogTxn(txn, doc, now);
      final isNew = beforeRow == null;
      final changes = isNew ? '' : AuditDiff.describe(beforeRow, map);
      await _audit(
        txn,
        action: isNew ? 'create' : 'update',
        id: id,
        summary: isNew
            ? 'إنشاء ${doc.docNumber} (${kept.length} سطر)'
            : (changes.isEmpty ? 'تعديل الأسطر أو الدفعات' : changes),
        before: isNew ? '' : AuditDiff.snapshot(beforeRow),
        after: AuditDiff.snapshot(map, itemsCount: kept.length),
      );
      // القيود المزدوجة للمبيعات والتحصيل — داخل المعاملة نفسها (2.2.0).
      await _postSaleAndPaymentsTxn(txn, doc, id, now);
      await _enqueueInvoiceMutationTxn(
        txn,
        id,
        InvoiceSyncOperation.upsert,
        now,
      );
      return id;
    });
  }

  /// بناء/تحديث سجل العميل تلقائياً من رأس المستند.
  Future<void> _upsertCustomerTxn(
    DatabaseExecutor txn,
    InvoiceDoc doc,
    String now,
  ) async {
    final name = doc.clientName.trim();
    if (name.isEmpty) return;
    try {
      final existing = await txn.query(
        'customers',
        where: 'name = ?',
        whereArgs: [name],
        limit: 1,
      );
      if (existing.isEmpty) {
        // البحث بالاسم المطبع (توحيد الهمزات والتاء المربوطة).
        final all = await txn.query('customers', columns: ['id', 'name']);
        int? matchId;
        for (final row in all) {
          final n = '${row['name'] ?? ''}';
          if (normalizeArabic(n) == normalizeArabic(name)) {
            matchId = row['id'] as int?;
            break;
          }
        }
        if (matchId != null) {
          await txn.update(
            'customers',
            {'updated_at': now},
            where: 'id = ?',
            whereArgs: [matchId],
          );
          return;
        }
        await txn.insert(
          'customers',
          CustomerRecord(name: name).toMap(nowIso: now),
        );
        return;
      }
      await txn.update(
        'customers',
        {'updated_at': now},
        where: 'id = ?',
        whereArgs: [existing.first['id']],
      );
    } catch (_) {
      // بناء السجل تحسين لا يفشل الحفظ أبداً.
    }
  }

  /// بناء/تحديث كتالوج الأصناف تلقائياً من أسطر المستند.
  Future<void> _upsertCatalogTxn(
    DatabaseExecutor txn,
    InvoiceDoc doc,
    String now,
  ) async {
    try {
      final rows = await txn.query('catalog_items');
      final byKey = <String, Map<String, Object?>>{
        for (final r in rows) '${r['key'] ?? ''}': r,
      };
      for (final item in doc.items) {
        if (item.isEmpty) continue;
        final type = item.type.trim();
        final code = item.code.trim();
        if (type.isEmpty && code.isEmpty) continue;
        final key = type.isNotEmpty
            ? 't:${normalizeArabic(type)}'
            : 'c:${code.toLowerCase()}';
        final price = (item.unitPrice != null && item.unitPrice! > 0)
            ? item.unitPrice
            : null;
        final existing = byKey[key];
        if (existing == null) {
          final rec = CatalogItemRecord(
            key: key,
            name: type.isNotEmpty ? type : code,
            code: code,
            defaultPrice: price,
          );
          await txn.insert('catalog_items', rec.toMap(nowIso: now));
          byKey[key] = rec.toMap(nowIso: now);
        } else {
          final updates = <String, Object?>{'updated_at': now};
          if (price != null) updates['default_price'] = price;
          if (code.isNotEmpty && '${existing['code'] ?? ''}'.isEmpty) {
            updates['code'] = code;
          }
          await txn.update(
            'catalog_items',
            updates,
            where: 'id = ?',
            whereArgs: [existing['id']],
          );
        }
      }
    } catch (_) {
      // بناء الكتالوج تحسين لا يفشل الحفظ أبداً.
    }
  }

  /// حذف مستند نهائياً مع أصنافه ودفعاته.
  Future<void> deleteInvoice(int id) => guardWrite(() => _deleteInvoiceRaw(id));

  Future<void> _deleteInvoiceRaw(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      final r = await txn.query(
        'invoices',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      final row = r.isEmpty ? null : Map<String, Object?>.from(r.first);
      if (row != null) {
        await _enqueueInvoiceMutationTxn(
          txn,
          id,
          InvoiceSyncOperation.delete,
          nowIso(),
        );
      }
      await txn.delete(
        'journal',
        where: 'source_id = ? AND source_type IN (?, ?, ?)',
        whereArgs: [
          id,
          JournalSource.sale,
          JournalSource.creditNote,
          JournalSource.payment,
        ],
      );
      await txn.delete('payments', where: 'invoice_id = ?', whereArgs: [id]);
      await txn.delete(
        'invoice_items',
        where: 'invoice_id = ?',
        whereArgs: [id],
      );
      await txn.delete('invoices', where: 'id = ?', whereArgs: [id]);
      if (row != null) {
        await _audit(
          txn,
          action: 'delete',
          id: id,
          summary: 'حذف ${row['doc_number'] ?? id}',
          before: AuditDiff.snapshot(row),
        );
      }
    });
  }

  /// إعادة إدراج مستند محذوف بنفس المعرف وبياناته ودفعاته (لتراجع عن
  /// الحذف). يعمل حتى لو أنشئ مستندات أخرى بعد الحذف.
  Future<void> restoreInvoice(InvoiceDoc doc) =>
      guardWrite(() => _restoreInvoiceRaw(doc));

  Future<void> _restoreInvoiceRaw(InvoiceDoc doc) async {
    final db = await database;
    await db.transaction((txn) async {
      _normalizeInvoicePayments(doc);
      if (doc.docNumber.trim().isEmpty) {
        doc.docNumber = await _nextInvoiceNumberTxn(
          txn,
          doc.docType,
          excludeId: doc.id,
        );
      } else if (await _invoiceNumberExistsTxn(
        txn,
        doc.docType,
        doc.docNumber,
        excludeId: doc.id,
      )) {
        throw StateError('رقم المستند مستخدم مسبقاً: ${doc.docNumber}');
      }
      final map = doc.toMap(nowIso: nowIso());
      if (doc.id != null) map['id'] = doc.id;
      final id = await txn.insert('invoices', map);
      doc.id = id;
      final kept = doc.items.where((e) => !e.isEmpty).toList();
      for (var i = 0; i < kept.length; i++) {
        await txn.insert(
          'invoice_items',
          kept[i].toMap(invoiceId: id, orderIndex: i),
        );
      }
      for (final pay in doc.payments) {
        if (pay.amount <= 0) continue;
        await txn.insert('payments', pay.toMap(invoiceId: id));
      }
      await _upsertCustomerTxn(txn, doc, nowIso());
      await _upsertCatalogTxn(txn, doc, nowIso());
      await _postSaleAndPaymentsTxn(txn, doc, id, nowIso());
      await _audit(
        txn,
        action: 'restore',
        id: id,
        summary: 'استرجاع ${doc.docNumber}',
        after: AuditDiff.snapshot(map, itemsCount: kept.length),
      );
      await _enqueueInvoiceMutationTxn(
        txn,
        id,
        InvoiceSyncOperation.upsert,
        nowIso(),
      );
    });
  }

  /// تفعيل طابور الفواتير اختياريًا بعد موافقة المستخدم الصريحة.
  /// لا يضيف الفواتير القديمة إلى outbox ولا ينشئ اتصالًا شبكيًا.
  Future<void> enableOptionalInvoiceSync({
    required String tenantId,
    required String userId,
    required String deviceId,
    required bool userConfirmed,
  }) => guardWrite(
    () => _enableOptionalInvoiceSyncRaw(
      tenantId: tenantId,
      userId: userId,
      deviceId: deviceId,
      userConfirmed: userConfirmed,
    ),
  );

  Future<void> _enableOptionalInvoiceSyncRaw({
    required String tenantId,
    required String userId,
    required String deviceId,
    required bool userConfirmed,
  }) async {
    if (!userConfirmed) {
      throw StateError('يلزم تأكيد صريح لتفعيل مزامنة الفواتير.');
    }
    if (![tenantId, userId, deviceId].every(isSyncUuid)) {
      throw const FormatException('معرّف المزامنة ليس UUID صالحًا.');
    }
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('sync_profile', where: 'id = 1', limit: 1);
      if (rows.isEmpty) throw StateError('ملف المزامنة المحلي غير مهيأ.');
      final profile = rows.first;
      if ((profile['needs_review'] as num?)?.toInt() == 1) {
        throw StateError(
          'تغيرت قاعدة الأعمال باستعادة/استبدال جماعي؛ يلزم تدقيق المزامنة قبل إعادة التفعيل.',
        );
      }
      final previousTenant = profile['tenant_id'] as String?;
      final previousUser = profile['user_id'] as String?;
      final contextChanged =
          previousTenant != tenantId ||
          previousUser != userId ||
          profile['device_id'] != deviceId;
      if (contextChanged && previousTenant != null) {
        final queued = await txn.query(
          'sync_outbox',
          columns: ['id'],
          limit: 1,
        );
        if (queued.isNotEmpty) {
          throw StateError(
            'أنه المزامنة المعلقة قبل تغيير هوية/جهاز المزامنة.',
          );
        }
        if (previousTenant != tenantId || previousUser != userId) {
          final synced = await txn.query(
            'sync_entity_state',
            columns: ['entity_id'],
            where: 'server_version IS NOT NULL',
            limit: 1,
          );
          if (synced.isNotEmpty) {
            throw StateError(
              'لا يمكن نقل قاعدة مرتبطة بمنشأة/مستخدم آخر ضمن هذه الشريحة.',
            );
          }
          await txn.delete('sync_entity_state');
        }
      }
      final now = nowIso();
      await txn.update('sync_profile', {
        'enabled': 1,
        'tenant_id': tenantId.toLowerCase(),
        'user_id': userId.toLowerCase(),
        'device_id': deviceId.toLowerCase(),
        'consented_at': now,
        'updated_at': now,
      }, where: 'id = 1');
    });
  }

  /// إيقاف العامل المستقبلي مع إبقاء الأحداث المحلية كما هي.
  Future<void> pauseOptionalInvoiceSync() =>
      guardWrite(() => _pauseOptionalInvoiceSyncRaw());

  Future<void> _pauseOptionalInvoiceSyncRaw() async {
    final db = await database;
    await db.update('sync_profile', {
      'enabled': 0,
      'updated_at': nowIso(),
    }, where: 'id = 1');
  }

  Future<InvoiceSyncProfile?> getInvoiceSyncProfile() async {
    final db = await database;
    final rows = await db.query('sync_profile', where: 'id = 1', limit: 1);
    return rows.isEmpty ? null : InvoiceSyncProfile.fromMap(rows.first);
  }

  Future<int> pendingInvoiceSyncCount() async {
    final db = await database;
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS n FROM sync_outbox WHERE status <> 'conflict'",
    );
    return (rows.first['n'] as num?)?.toInt() ?? 0;
  }

  /// قراءة تشخيصية للصفوف المحلية؛ لا تنفذ إرسالًا.
  Future<List<InvoiceOutboxChange>> invoiceOutboxSnapshot() async {
    final db = await database;
    final rows = await db.query('sync_outbox', orderBy: 'id ASC');
    return [
      for (final row in rows)
        InvoiceOutboxChange.fromMap(Map<String, Object?>.from(row)),
    ];
  }

  /// يسترد claim عالقًا بعد إغلاق التطبيق مع إبقاء الطلب ومفتاحه كما هما.
  Future<void> recoverInvoiceSyncClaims() =>
      guardWrite(() => _recoverInvoiceSyncClaimsRaw());

  Future<void> _recoverInvoiceSyncClaimsRaw() async {
    final db = await database;
    final now = nowIso();
    await db.update('sync_outbox', {
      'status': 'pending',
      'last_error': 'interrupted',
      'updated_at': now,
    }, where: "status = 'in_flight'");
  }

  /// حجز أقدم حدث جاهز ذريًا؛ يمنع تشغيل حدث أحدث للفاتورة نفسها قبله.
  Future<ClaimedInvoiceSyncChange?> claimNextInvoiceSyncChange() =>
      guardWrite(() => _claimNextInvoiceSyncChangeRaw());

  Future<ClaimedInvoiceSyncChange?> _claimNextInvoiceSyncChangeRaw() async {
    final db = await database;
    return db.transaction((txn) async {
      final profiles = await txn.query(
        'sync_profile',
        where: 'id = 1',
        limit: 1,
      );
      if (profiles.isEmpty) return null;
      final profile = InvoiceSyncProfile.fromMap(profiles.first);
      if (!profile.enabled || profile.tenantId == null) return null;
      final now = nowIso();
      final rows = await txn.rawQuery(
        '''
        SELECT o.* FROM sync_outbox o
        WHERE o.tenant_id = ? AND o.status = 'pending'
          AND o.next_attempt_at <= ?
          AND NOT EXISTS (
            SELECT 1 FROM sync_outbox older
            WHERE older.tenant_id = o.tenant_id
              AND older.entity_id = o.entity_id
              AND older.id < o.id
              AND older.status IN ('pending', 'in_flight', 'conflict')
          )
        ORDER BY o.id ASC LIMIT 1
        ''',
        [profile.tenantId, now],
      );
      if (rows.isEmpty) return null;
      final row = Map<String, Object?>.from(rows.first);
      final localId = (row['local_id'] as num).toInt();
      final stateRows = await txn.query(
        'sync_entity_state',
        where: 'tenant_id = ? AND local_id = ? AND entity_id = ?',
        whereArgs: [profile.tenantId, localId, row['entity_id']],
        limit: 1,
      );
      if (stateRows.isEmpty) {
        throw StateError('هوية الفاتورة المعلقة غير موجودة محليًا.');
      }
      final state = stateRows.first;
      final baseVersion =
          (row['base_server_version'] as num?)?.toInt() ??
          (state['server_version'] as num?)?.toInt() ??
          0;
      final attemptCount = (row['attempt_count'] as num?)?.toInt() ?? 0;
      await txn.update(
        'sync_outbox',
        {
          'status': 'in_flight',
          'base_server_version': baseVersion,
          'attempt_count': attemptCount + 1,
          'updated_at': now,
        },
        where: 'id = ? AND status = ?',
        whereArgs: [row['id'], 'pending'],
      );
      row['status'] = 'in_flight';
      row['base_server_version'] = baseVersion;
      row['attempt_count'] = attemptCount + 1;
      return ClaimedInvoiceSyncChange(
        profile: profile,
        change: InvoiceOutboxChange.fromMap(row),
      );
    });
  }

  Future<void> retryInvoiceSyncChange(
    int outboxId, {
    required String safeErrorCode,
    required DateTime nextAttemptAt,
  }) => guardWrite(
    () => _retryInvoiceSyncChangeRaw(
      outboxId,
      safeErrorCode: safeErrorCode,
      nextAttemptAt: nextAttemptAt,
    ),
  );

  Future<void> _retryInvoiceSyncChangeRaw(
    int outboxId, {
    required String safeErrorCode,
    required DateTime nextAttemptAt,
  }) async {
    final db = await database;
    final updated = await db.update(
      'sync_outbox',
      {
        'status': 'pending',
        'last_error': safeErrorCode,
        'next_attempt_at': nextAttemptAt.toIso8601String(),
        'updated_at': nowIso(),
      },
      where: "id = ? AND status = 'in_flight'",
      whereArgs: [outboxId],
    );
    if (updated != 1) throw StateError('تعذر إعادة صف outbox للمحاولة.');
  }

  Future<void> recordInvoiceSyncConflict(
    int outboxId, {
    required int serverVersion,
    Map<String, Object?>? serverDocument,
  }) => guardWrite(
    () => _recordInvoiceSyncConflictRaw(
      outboxId,
      serverVersion: serverVersion,
      serverDocument: serverDocument,
    ),
  );

  Future<void> _recordInvoiceSyncConflictRaw(
    int outboxId, {
    required int serverVersion,
    Map<String, Object?>? serverDocument,
  }) async {
    final db = await database;
    final updated = await db.update(
      'sync_outbox',
      {
        'status': 'conflict',
        'conflict_server_version': serverVersion,
        'conflict_payload_json': serverDocument == null
            ? null
            : jsonEncode(serverDocument),
        'last_error': 'version_conflict',
        'updated_at': nowIso(),
      },
      where: "id = ? AND status = 'in_flight'",
      whereArgs: [outboxId],
    );
    if (updated != 1) throw StateError('تعذر حفظ تعارض الفاتورة.');
  }

  Future<void> completeInvoiceSyncChange(
    InvoiceOutboxChange change, {
    required int serverVersion,
  }) => guardWrite(
    () => _completeInvoiceSyncChangeRaw(change, serverVersion: serverVersion),
  );

  Future<void> _completeInvoiceSyncChangeRaw(
    InvoiceOutboxChange change, {
    required int serverVersion,
  }) async {
    if (serverVersion <= (change.baseServerVersion ?? 0)) {
      throw StateError('إصدار الخادم لا يتقدم عن الإصدار الأساسي.');
    }
    final db = await database;
    await db.transaction((txn) async {
      final updated = await txn.update(
        'sync_entity_state',
        {
          'server_version': serverVersion,
          'last_synced_at': nowIso(),
          'updated_at': nowIso(),
        },
        where: 'tenant_id = ? AND local_id = ? AND entity_id = ?',
        whereArgs: [change.tenantId, change.localId, change.entityId],
      );
      if (updated != 1) throw StateError('هوية الفاتورة غير موجودة للإقرار.');
      final removed = await txn.delete(
        'sync_outbox',
        where: "id = ? AND operation_id = ? AND status = 'in_flight'",
        whereArgs: [change.id, change.operationId],
      );
      if (removed != 1) throw StateError('صف outbox تغير قبل الإقرار.');
    });
  }

  Future<void> _enqueueInvoiceMutationTxn(
    DatabaseExecutor txn,
    int localId,
    InvoiceSyncOperation operation,
    String now,
  ) async {
    final profiles = await txn.query('sync_profile', where: 'id = 1', limit: 1);
    if (profiles.isEmpty ||
        (profiles.first['enabled'] as num?)?.toInt() != 1 ||
        (profiles.first['needs_review'] as num?)?.toInt() == 1) {
      return;
    }
    final tenantId = profiles.first['tenant_id'] as String?;
    if (tenantId == null) return;
    var states = await txn.query(
      'sync_entity_state',
      where: 'tenant_id = ? AND local_id = ?',
      whereArgs: [tenantId, localId],
      limit: 1,
    );
    if (states.isEmpty && operation == InvoiceSyncOperation.delete) return;
    if (states.isEmpty) {
      await txn.insert('sync_entity_state', {
        'tenant_id': tenantId,
        'local_id': localId,
        'entity_id': newSyncUuid(),
        'server_version': null,
        'created_at': now,
        'updated_at': now,
      });
      states = await txn.query(
        'sync_entity_state',
        where: 'tenant_id = ? AND local_id = ?',
        whereArgs: [tenantId, localId],
        limit: 1,
      );
    }
    final state = states.single;
    final entityId = '${state['entity_id']}';
    final prior = await txn.query(
      'sync_outbox',
      where: 'tenant_id = ? AND entity_id = ?',
      whereArgs: [tenantId, entityId],
      orderBy: 'id ASC',
    );
    if (operation == InvoiceSyncOperation.delete) {
      final serverVersion = (state['server_version'] as num?)?.toInt();
      final couldHaveReachedServer =
          serverVersion != null ||
          prior.any(
            (row) =>
                ((row['attempt_count'] as num?)?.toInt() ?? 0) > 0 ||
                row['status'] == 'in_flight' ||
                row['status'] == 'conflict',
          );
      if (!couldHaveReachedServer) {
        await txn.delete(
          'sync_outbox',
          where: 'tenant_id = ? AND entity_id = ?',
          whereArgs: [tenantId, entityId],
        );
        await txn.delete(
          'sync_entity_state',
          where: 'tenant_id = ? AND local_id = ?',
          whereArgs: [tenantId, localId],
        );
        return;
      }
    }
    final payload = operation == InvoiceSyncOperation.upsert
        ? await _invoiceSyncPayloadTxn(txn, localId)
        : null;
    final unsent = await txn.query(
      'sync_outbox',
      where:
          "tenant_id = ? AND entity_id = ? AND status = 'pending' AND attempt_count = 0",
      whereArgs: [tenantId, entityId],
      orderBy: 'id DESC',
      limit: 1,
    );
    final operationId = newSyncUuid();
    final data = <String, Object?>{
      'operation_id': operationId,
      'operation': operation.name,
      'base_server_version': null,
      'payload_json': payload,
      'status': 'pending',
      'attempt_count': 0,
      'next_attempt_at': now,
      'last_error': '',
      'conflict_server_version': null,
      'conflict_payload_json': null,
      'updated_at': now,
    };
    if (unsent.isNotEmpty) {
      await txn.update(
        'sync_outbox',
        data,
        where: 'id = ?',
        whereArgs: [unsent.first['id']],
      );
    } else {
      await txn.insert('sync_outbox', {
        'tenant_id': tenantId,
        'entity_type': 'invoice',
        'local_id': localId,
        'entity_id': entityId,
        'created_at': now,
        ...data,
      });
    }
  }

  Future<String> _invoiceSyncPayloadTxn(
    DatabaseExecutor txn,
    int localId,
  ) async {
    final invoices = await txn.query(
      'invoices',
      where: 'id = ?',
      whereArgs: [localId],
      limit: 1,
    );
    if (invoices.isEmpty) throw StateError('الفاتورة غير موجودة لإنشاء لقطة.');
    final header = Map<String, Object?>.from(invoices.first)
      ..remove('id')
      // source_doc_id هو integer محلي ولا يصلح كمرجع بين الأجهزة.
      ..['source_doc_id'] = null;
    final itemRows = await txn.query(
      'invoice_items',
      where: 'invoice_id = ?',
      whereArgs: [localId],
      orderBy: 'order_index ASC, id ASC',
    );
    final paymentRows = await txn.query(
      'payments',
      where: 'invoice_id = ?',
      whereArgs: [localId],
      orderBy: 'date_iso ASC, id ASC',
    );
    final items = [
      for (final row in itemRows)
        Map<String, Object?>.from(row)
          ..remove('id')
          ..remove('invoice_id'),
    ];
    final payments = [
      for (final row in paymentRows)
        Map<String, Object?>.from(row)
          ..remove('id')
          ..remove('invoice_id'),
    ];
    return jsonEncode({
      'format_version': 1,
      'invoice': header,
      'items': items,
      'payments': payments,
    });
  }

  Future<void> _markInvoiceSyncNeedsReviewTxn(DatabaseExecutor txn) async {
    await txn.update('sync_profile', {
      'enabled': 0,
      'needs_review': 1,
      'updated_at': nowIso(),
    }, where: 'id = 1 AND tenant_id IS NOT NULL');
  }

  /// استبدال لقطة كاملة لجداول الأعمال في معاملة واحدة.
  /// تُفحص البنية والقيم والعلاقات أولاً داخل المعاملة وقبل أول حذف؛ وأي
  /// فشل في الإدراج أو القيود يعيد قاعدة البيانات إلى حالتها السابقة.
  Future<int> replaceAllBackupTables(
    Map<String, List<Map<String, Object?>>> tables,
  ) => guardWrite(() => _replaceAllBackupTablesRaw(tables));

  Future<int> _replaceAllBackupTablesRaw(
    Map<String, List<Map<String, Object?>>> tables,
  ) async {
    final db = await database;
    return db.transaction((txn) async {
      await _validateBackupTables(txn, tables);
      await _markInvoiceSyncNeedsReviewTxn(txn);

      for (final table in _backupDeleteOrder) {
        await txn.delete(table);
      }
      for (final table in _backupInsertOrder) {
        for (final row in tables[table]!) {
          await txn.insert(table, row);
        }
      }

      final foreignKeyErrors = await txn.rawQuery('PRAGMA foreign_key_check');
      if (foreignKeyErrors.isNotEmpty) {
        throw const FormatException(
          'تحتوي النسخة على روابط سجلات غير متوافقة.',
        );
      }
      return tables['invoices']!.length;
    });
  }

  Future<void> _validateBackupTables(
    DatabaseExecutor txn,
    Map<String, List<Map<String, Object?>>> tables,
  ) async {
    if (tables.length != backupTableNames.length ||
        backupTableNames.any((name) => !tables.containsKey(name))) {
      throw const FormatException(
        'النسخة لا تحتوي على جميع جداول الأعمال المطلوبة.',
      );
    }

    final columnsByTable = <String, List<Map<String, Object?>>>{};
    for (final table in backupTableNames) {
      final info = await txn.rawQuery('PRAGMA table_info($table)');
      if (info.isEmpty) {
        throw FormatException(
          'جدول النسخة غير موجود في قاعدة البيانات: $table',
        );
      }
      columnsByTable[table] = info;
      final columnNames = info.map((column) => '${column['name']}').toSet();
      final seenPrimaryKeys = <Object?>{};
      for (var index = 0; index < tables[table]!.length; index++) {
        final row = tables[table]![index];
        if (row.keys.toSet().length != row.length ||
            row.keys.any((key) => !columnNames.contains(key)) ||
            row.length != columnNames.length ||
            !columnNames.every(row.containsKey)) {
          throw FormatException(
            'أعمدة الصف رقم ${index + 1} في جدول $table لا تطابق مخطط التطبيق.',
          );
        }
        for (final column in info) {
          final name = '${column['name']}';
          final value = row[name];
          final required = (column['notnull'] as num?)?.toInt() == 1;
          final primaryKey = (column['pk'] as num?)?.toInt() ?? 0;
          final declaredType = '${column['type'] ?? ''}'.toUpperCase();
          if (value == null) {
            if (required) {
              throw FormatException('$table.$name لا يقبل قيمة فارغة.');
            }
            continue;
          }
          if (value is bool || value is Map || value is List) {
            throw FormatException('$table.$name يحتوي نوع قيمة غير مدعوم.');
          }
          if (value is num && !value.isFinite) {
            throw FormatException('$table.$name يحتوي رقماً غير محدود.');
          }
          if (declaredType.contains('INT') && value is! int) {
            throw FormatException('$table.$name يجب أن يكون عدداً صحيحاً.');
          }
          if ((declaredType.contains('REAL') ||
                  declaredType.contains('NUMERIC') ||
                  declaredType.contains('DECIMAL')) &&
              value is! num) {
            throw FormatException('$table.$name يجب أن يكون قيمة رقمية.');
          }
          if (declaredType.contains('TEXT') && value is! String) {
            throw FormatException('$table.$name يجب أن يكون نصاً.');
          }
          if (primaryKey > 0 && !seenPrimaryKeys.add(value)) {
            throw FormatException('معرّف مكرر في جدول $table.');
          }
        }
      }
    }

    // فحص المفاتيح الخارجية يدوياً قبل الحذف، حتى لا يؤدي ملف غير مترابط
    // إلى بدء عملية استبدال غير صالحة.
    for (final table in backupTableNames) {
      final foreignKeys = await txn.rawQuery('PRAGMA foreign_key_list($table)');
      for (final foreignKey in foreignKeys) {
        final parentTable = '${foreignKey['table'] ?? ''}';
        final childColumn = '${foreignKey['from'] ?? ''}';
        var parentColumn = '${foreignKey['to'] ?? ''}';
        if (parentColumn.isEmpty && tables.containsKey(parentTable)) {
          final parentInfo = columnsByTable[parentTable]!;
          parentColumn =
              '${parentInfo.firstWhere((column) => (column['pk'] as num?)?.toInt() == 1)['name']}';
        }
        if (!tables.containsKey(parentTable) || parentColumn.isEmpty) continue;
        final parentValues = tables[parentTable]!
            .map((row) => row[parentColumn])
            .toSet();
        for (final row in tables[table]!) {
          final value = row[childColumn];
          if (value != null && !parentValues.contains(value)) {
            throw FormatException(
              'الرابط $table.$childColumn يشير إلى سجل غير موجود في $parentTable.',
            );
          }
        }
      }
    }

    // تحقق من قيود UNIQUE والفهارس الفريدة قبل أول حذف.
    for (final table in backupTableNames) {
      final indexes = await txn.rawQuery('PRAGMA index_list($table)');
      for (final index in indexes) {
        if ((index['unique'] as num?)?.toInt() != 1) continue;
        final name = '${index['name'] ?? ''}'.replaceAll('"', '""');
        final indexColumns = await txn.rawQuery('PRAGMA index_info("$name")');
        final names = indexColumns
            .map((column) => '${column['name'] ?? ''}')
            .where((column) => column.isNotEmpty)
            .toList();
        if (names.isEmpty) continue;
        final seen = <String>{};
        for (final row in tables[table]!) {
          final values = [for (final column in names) row[column]];
          // SQLite يسمح بتكرار قيمة NULL في الفهرس الفريد.
          if (values.any((value) => value == null)) continue;
          if (!seen.add(jsonEncode(values))) {
            throw FormatException('قيمة فريدة مكررة في جدول $table.');
          }
        }
      }
    }

    final invoiceNumbers = <String>{};
    for (final row in tables['invoices']!) {
      final number = '${row['doc_number'] ?? ''}'.trim();
      if (number.isEmpty) continue;
      final key = '${row['doc_type']}|${number.toLowerCase()}';
      if (!invoiceNumbers.add(key)) {
        throw const FormatException('رقم مستند مكرر في النسخة الاحتياطية.');
      }
    }
    final purchaseNumbers = <String>{};
    for (final row in tables['purchases']!) {
      final number = '${row['doc_number'] ?? ''}'.trim();
      if (number.isEmpty) continue;
      if (!purchaseNumbers.add(number.toLowerCase())) {
        throw const FormatException('رقم مشتريات مكرر في النسخة الاحتياطية.');
      }
    }
  }

  /// استبدال كل بيانات القاعدة بقائمة مستندات (تُستخدم عند استعادة
  /// نسخة احتياطية) داخل معاملة واحدة لضمان عدم تلف البيانات.
  Future<int> replaceAllInvoices(
    List<InvoiceDoc> docs, {
    List<CustomerRecord>? customers,
    List<CatalogItemRecord>? catalogItems,
  }) => guardWrite(
    () => _replaceAllInvoicesRaw(
      docs,
      customers: customers,
      catalogItems: catalogItems,
    ),
  );

  Future<int> _replaceAllInvoicesRaw(
    List<InvoiceDoc> docs, {
    List<CustomerRecord>? customers,
    List<CatalogItemRecord>? catalogItems,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      await _markInvoiceSyncNeedsReviewTxn(txn);
      await txn.delete(
        'journal',
        where: 'source_type IN (?, ?, ?)',
        whereArgs: [
          JournalSource.sale,
          JournalSource.creditNote,
          JournalSource.payment,
        ],
      );
      await txn.delete('payments');
      await txn.delete('invoice_items');
      await txn.delete('invoices');
      await txn.delete('customers');
      // قوالب التكرار تشير لمعرفات الفواتير القديمة، فتُحذف مع الاستبدال الكامل.
      await txn.delete('recurring_templates');
      final now = nowIso();
      for (final doc in docs) {
        _normalizeInvoicePayments(doc);
        if (doc.docNumber.trim().isEmpty) {
          doc.docNumber = await _nextInvoiceNumberTxn(txn, doc.docType);
        } else if (await _invoiceNumberExistsTxn(
          txn,
          doc.docType,
          doc.docNumber,
        )) {
          throw StateError('رقم المستند مستخدم مسبقاً: ${doc.docNumber}');
        }
        final map = doc.toMap(nowIso: now);
        if (doc.id != null) map['id'] = doc.id;
        final id = await txn.insert('invoices', map);
        doc.id = id;
        final kept = doc.items.where((e) => !e.isEmpty).toList();
        for (var i = 0; i < kept.length; i++) {
          await txn.insert(
            'invoice_items',
            kept[i].toMap(invoiceId: id, orderIndex: i),
          );
        }
        for (final pay in doc.payments) {
          if (pay.amount <= 0) continue;
          await txn.insert('payments', pay.toMap(invoiceId: id));
        }
        await _upsertCustomerTxn(txn, doc, now);
        await _upsertCatalogTxn(txn, doc, now);
        await _postSaleAndPaymentsTxn(txn, doc, id, now);
      }
      // سجل العملاء يُعاد بناؤه من الملف إن وُجد، وإلا يُبنى من المستندات.
      if (customers != null && customers.isNotEmpty) {
        for (final c in customers) {
          await txn.insert(
            'customers',
            c.toMap(nowIso: now),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
      if (catalogItems != null && catalogItems.isNotEmpty) {
        for (final c in catalogItems) {
          await txn.insert(
            'catalog_items',
            c.toMap(nowIso: now),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      } else {
        for (final doc in docs) {
          await _upsertCustomerTxn(txn, doc, now);
          await _upsertCatalogTxn(txn, doc, now);
        }
      }
    });
    return docs.length;
  }

  // ---------- سجل العملاء ----------

  /// كل سجلات العملاء المحفوظة.
  Future<List<CustomerRecord>> getCustomers() async {
    try {
      final db = await database;
      final rows = await db.query('customers', orderBy: 'name');
      return [for (final r in rows) CustomerRecord.fromMap(r)];
    } catch (_) {
      return [];
    }
  }

  /// حفظ بيانات تواصل عميل (إنشاء أو تحديث بالاسم).
  Future<bool> saveCustomer(CustomerRecord customer) =>
      guardWrite(() => _saveCustomerRaw(customer));

  Future<bool> _saveCustomerRaw(CustomerRecord customer) async {
    try {
      final db = await database;
      final now = nowIso();
      if (customer.id == null) {
        final existing = await db.query(
          'customers',
          where: 'name = ?',
          whereArgs: [customer.name.trim()],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          customer.id = existing.first['id'] as int;
        }
      }
      if (customer.id == null) {
        await db.insert('customers', customer.toMap(nowIso: now));
      } else {
        await db.update(
          'customers',
          customer.toMap(nowIso: now),
          where: 'id = ?',
          whereArgs: [customer.id],
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// حذف سجل عميل من السجل (لا يحذف مستنداته).
  Future<bool> deleteCustomer(int id) =>
      guardWrite(() => _deleteCustomerRaw(id));

  Future<bool> _deleteCustomerRaw(int id) async {
    try {
      final db = await database;
      await db.delete('customers', where: 'id = ?', whereArgs: [id]);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---------- الولاء والكوبونات والتقسيط (v18) ----------

  /// قراءة جميع حسابات الولاء.
  Future<List<Map<String, Object?>>> getLoyaltyAccounts() async {
    final db = await database;
    return db.query('loyalty_accounts', orderBy: 'customer_name');
  }

  /// قراءة أو إنشاء حساب ولاء لعميل (يعيد الصف).
  Future<Map<String, Object?>> upsertLoyaltyAccount(String customerName) async {
    final db = await database;
    final now = nowIso();
    final existing = await db.query(
      'loyalty_accounts',
      where: 'customer_name = ?',
      whereArgs: [customerName.trim()],
      limit: 1,
    );
    if (existing.isNotEmpty) return existing.first;
    await db.insert('loyalty_accounts', {
      'customer_name': customerName.trim(),
      'points': 0.0,
      'created_at': now,
      'updated_at': now,
    });
    return (await db.query(
      'loyalty_accounts',
      where: 'customer_name = ?',
      whereArgs: [customerName.trim()],
      limit: 1,
    )).first;
  }

  /// إضافة نقاط إلى حساب عميل وتسجيل الحركة (داخل معاملة).
  Future<void> addLoyaltyPoints(
    String customerName,
    double delta,
    String reason, {
    int? invoiceId,
  }) => guardWrite(
    () =>
        _addLoyaltyPointsRaw(customerName, delta, reason, invoiceId: invoiceId),
  );

  Future<void> _addLoyaltyPointsRaw(
    String customerName,
    double delta,
    String reason, {
    int? invoiceId,
  }) async {
    final db = await database;
    final now = nowIso();
    await db.transaction((txn) async {
      final acc = await txn.query(
        'loyalty_accounts',
        where: 'customer_name = ?',
        whereArgs: [customerName.trim()],
        limit: 1,
      );
      double current = 0;
      int? accId;
      if (acc.isNotEmpty) {
        current = (acc.first['points'] as num?)?.toDouble() ?? 0;
        accId = acc.first['id'] as int?;
      } else {
        accId = await txn.insert('loyalty_accounts', {
          'customer_name': customerName.trim(),
          'points': 0.0,
          'created_at': now,
          'updated_at': now,
        });
      }
      // منع الرصيد السالب: لا نقبل تخفيضاً يتجاوز الرصيد الحالي.
      final newPoints = current + delta;
      if (newPoints < 0) {
        throw StateError(
          'رصيد النقاط لا يكفي للاسترداد (الحالي $current، المطلوب ${-delta}).',
        );
      }
      await txn.update(
        'loyalty_accounts',
        {'points': newPoints, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [accId],
      );
      await txn.insert('loyalty_transactions', {
        'customer_name': customerName.trim(),
        'delta': delta,
        'reason': reason,
        'invoice_id': invoiceId,
        'created_at': now,
      });
    });
  }

  /// استرداد نقاط عبر [LoyaltyEngine.redeem] — يرفض الرصيد الأقل من الحد
  /// الأدنى أو الأقل من المطلوب، ويعيد قيمة الخصم أو null. التخفيض داخل
  /// معاملة واحدة مع تسجيل الحركة.
  Future<double?> redeemLoyaltyPoints(
    String customerName,
    double points, {
    required LoyaltyPolicy policy,
    String reason = 'استرداد نقاط',
  }) async {
    if (points <= 0) return null;
    final db = await database;
    final now = nowIso();
    double? value;
    await db.transaction((txn) async {
      final acc = await txn.query(
        'loyalty_accounts',
        where: 'customer_name = ?',
        whereArgs: [customerName.trim()],
        limit: 1,
      );
      if (acc.isEmpty) {
        value = null;
        return;
      }
      final current = (acc.first['points'] as num?)?.toDouble() ?? 0;
      final account = LoyaltyAccount(
        id: acc.first['id'] as int?,
        customerName: customerName.trim(),
        points: current,
      );
      final result = LoyaltyEngine.redeem(account, points, policy: policy);
      if (result == null) {
        value = null;
        return;
      }
      final after = result.$1;
      value = result.$2;
      await txn.update(
        'loyalty_accounts',
        {'points': after.points, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [after.id],
      );
      await txn.insert('loyalty_transactions', {
        'customer_name': customerName.trim(),
        'delta': -points,
        'reason': reason,
        'created_at': now,
      });
    });
    return value;
  }

  /// كسب النقاط من فاتورة مدفوعة وفق سياسة معيّنة — داخل guardWrite
  /// لمنع تبديل المتجر أثناء الكتابة. يعيد عدد النقاط المكتسبة (0 إن لم
  /// يُفعّل الولاء أو لم تستوفِ الفاتورة الشروط).
  Future<double> earnLoyaltyFromInvoice(
    InvoiceDoc doc, {
    required LoyaltyPolicy policy,
  }) async {
    final pts = LoyaltyEngine.earnedPoints(doc, policy: policy);
    if (pts <= 0) return 0;
    final client = doc.clientName.trim();
    if (client.isEmpty) return 0;
    await guardWrite(() async {
      await addLoyaltyPoints(
        client,
        pts,
        'كسب من فاتورة ${doc.docNumber}',
        invoiceId: doc.id,
      );
    });
    return pts;
  }

  /// قراءة سجل حركات النقاط لعميل.
  Future<List<Map<String, Object?>>> getLoyaltyTransactions(
    String customerName,
  ) async {
    final db = await database;
    return db.query(
      'loyalty_transactions',
      where: 'customer_name = ?',
      whereArgs: [customerName.trim()],
      orderBy: 'created_at DESC',
    );
  }

  /// قراءة جميع الكوبونات.
  Future<List<Map<String, Object?>>> getCoupons() async {
    final db = await database;
    return db.query('coupons', orderBy: 'code');
  }

  /// التحقق من كوبون بلا استهلاك — يقرأ الكوبون ويتحقق من صلاحيته ويحسب
  /// الخصم، لكن لا يزيد `used_count`. يُستدعى قبل حفظ الفاتورة لتقديم
  /// الخصم للمستخدم، ثم [consumeCoupon] بعد نجاح الحفظ. يعيد (الخصم،
  /// الكوبون الحالي) أو null عند عدم الصلاحية.
  Future<({double discount, Coupon coupon})?> validateCoupon(
    String code,
    double amount, {
    DateTime? now,
  }) async {
    if (code.trim().isEmpty || amount <= 0) return null;
    final db = await database;
    final rows = await db.query(
      'coupons',
      where: 'LOWER(code) = ?',
      whereArgs: [code.trim().toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final coupon = Coupon.fromMap(rows.first);
    final discount = CouponEngine.validateAndDiscount(
      code,
      [coupon],
      amount,
      now: now,
    );
    if (discount == null) return null;
    return (discount: discount, coupon: coupon);
  }

  /// استهلاك كوبون بعد نجاح حفظ الفاتورة — يزيد `used_count` ذرياً داخل
  /// معاملة + [guardWrite] ويفرض `max_uses`. يعيد false إن لم يعد صالحاً
  /// (فُقد أو تجاوز الحد أثناء الحفظ) فيُترك الخصم في الفاتورة لكن دون
  /// استهلاك الكوبون (مسار آمن). يُرجى استدعاء [validateCoupon] أولاً.
  Future<bool> consumeCoupon(String code, {DateTime? now}) async {
    if (code.trim().isEmpty) return false;
    final db = await database;
    final ts = nowIso();
    var ok = false;
    await guardWrite(() async {
      await db.transaction((txn) async {
        final rows = await txn.query(
          'coupons',
          where: 'LOWER(code) = ?',
          whereArgs: [code.trim().toLowerCase()],
          limit: 1,
        );
        if (rows.isEmpty) return;
        final coupon = Coupon.fromMap(rows.first);
        // تحقق نهائي من الصلاحية (قد تغيرت أثناء الحفظ).
        if (!coupon.isValid(now: now)) return;
        final updated = coupon.afterUse;
        await txn.update(
          'coupons',
          {
            'used_count': updated.usedCount,
            'active':
                updated.usedCount < updated.maxUses || updated.maxUses == 0
                ? 1
                : 0,
            'updated_at': ts,
          },
          where: 'id = ?',
          whereArgs: [updated.id],
        );
        ok = true;
      });
    });
    return ok;
  }

  /// تطبيق كوبون عند إتمام البيع: يتحقق من الصلاحية ويزيد `used_count`
  /// ذرياً (CASTMized بـ max_uses) داخل معاملة واحدة عبر [guardWrite].
  /// يعيد (الخصم على المبلغ، الكوبون بعد الاستخدام) أو null عند عدم
  /// الصلاحية. يستخدم [CouponEngine.validateAndDiscount] ثم [Coupon.afterUse].
  ///
  /// تنبيه: يستهلك الكوبون فوراً — لاستخدام آمن مع حفظ الفاتورة استخدم
  /// [validateCoupon] ثم [consumeCoupon] بعد نجاح الحفظ.
  Future<({double discount, Coupon coupon})?> applyCouponAtCheckout(
    String code,
    double amount, {
    DateTime? now,
  }) async {
    if (code.trim().isEmpty || amount <= 0) return null;
    final db = await database;
    final ts = nowIso();
    ({double discount, Coupon coupon})? result;
    await guardWrite(() async {
      await db.transaction((txn) async {
        final rows = await txn.query(
          'coupons',
          where: 'LOWER(code) = ?',
          whereArgs: [code.trim().toLowerCase()],
          limit: 1,
        );
        if (rows.isEmpty) {
          result = null;
          return;
        }
        final coupon = Coupon.fromMap(rows.first);
        final discount = CouponEngine.validateAndDiscount(
          code,
          [coupon],
          amount,
          now: now,
        );
        if (discount == null) {
          result = null;
          return;
        }
        // زيادة العداد ذرية + فرض max_uses.
        final updated = coupon.afterUse;
        await txn.update(
          'coupons',
          {
            'used_count': updated.usedCount,
            'active':
                updated.usedCount < updated.maxUses || updated.maxUses == 0
                ? 1
                : 0,
            'updated_at': ts,
          },
          where: 'id = ?',
          whereArgs: [updated.id],
        );
        result = (discount: discount, coupon: updated);
      });
    });
    return result;
  }

  /// حفظ كوبون (إدراج أو تحديث بالكود).
  Future<int> saveCouponRow(Map<String, Object?> row) =>
      guardWrite(() => _saveCouponRowRaw(row));

  Future<int> _saveCouponRowRaw(Map<String, Object?> row) async {
    final db = await database;
    final now = nowIso();
    if (row['id'] == null) {
      final existing = await db.query(
        'coupons',
        where: 'code = ?',
        whereArgs: ['${row['code'] ?? ''}'],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        row['id'] = existing.first['id'];
      }
    }
    final data = Map<String, Object?>.from(row)
      ..['updated_at'] = now
      ..['created_at'] = row['created_at'] ?? now;
    if (row['id'] == null) {
      return db.insert('coupons', data);
    }
    await db.update('coupons', data, where: 'id = ?', whereArgs: [row['id']]);
    return row['id'] as int;
  }

  /// حذف كوبون.
  Future<bool> deleteCoupon(int id) => guardWrite(() => _deleteCouponRaw(id));

  Future<bool> _deleteCouponRaw(int id) async {
    final db = await database;
    await db.delete('coupons', where: 'id = ?', whereArgs: [id]);
    return true;
  }

  /// قراءة دفعات فاتورة.
  Future<List<Map<String, Object?>>> getInstallments(int invoiceId) async {
    final db = await database;
    return db.query(
      'installments',
      where: 'invoice_id = ?',
      whereArgs: [invoiceId],
      orderBy: 'sequence ASC',
    );
  }

  /// حفظ جدول دفعات لفاتورة (يحذف القديم ثم يدرج الجديد).
  Future<void> saveInstallments(
    int invoiceId,
    List<Map<String, Object?>> rows,
  ) => guardWrite(() => _saveInstallmentsRaw(invoiceId, rows));

  Future<void> _saveInstallmentsRaw(
    int invoiceId,
    List<Map<String, Object?>> rows,
  ) async {
    final db = await database;
    final now = nowIso();
    await db.transaction((txn) async {
      await txn.delete(
        'installments',
        where: 'invoice_id = ?',
        whereArgs: [invoiceId],
      );
      for (final r in rows) {
        await txn.insert('installments', {
          ...r,
          'invoice_id': invoiceId,
          'created_at': r['created_at'] ?? now,
          'updated_at': now,
        });
      }
    });
  }

  /// تعليم دفعة كمدفوعة.
  Future<void> markInstallmentPaid(int installmentId, String paidDateIso) =>
      guardWrite(() => _markInstallmentPaidRaw(installmentId, paidDateIso));

  Future<void> _markInstallmentPaidRaw(
    int installmentId,
    String paidDateIso,
  ) async {
    final db = await database;
    await db.update(
      'installments',
      {'paid': 1, 'paid_date_iso': paidDateIso, 'updated_at': nowIso()},
      where: 'id = ?',
      whereArgs: [installmentId],
    );
  }

  /// دمج عميل مكرر في سجل مرجعي — داخل معاملة واحدة مع سجل تدقيق
  /// ونسخ كامل للبيانات قبل الحذف (قابل للاستعادة من سجل التدقيق).
  Future<bool> mergeCustomers({
    required int keepId,
    required int dropId,
    required String keepName,
    required String dropName,
  }) async {
    if (keepId == dropId) return false;
    final db = await database;
    return db.transaction((txn) async {
      final keepRows = await txn.query(
        'customers',
        where: 'id = ?',
        whereArgs: [keepId],
        limit: 1,
      );
      final dropRows = await txn.query(
        'customers',
        where: 'id = ?',
        whereArgs: [dropId],
        limit: 1,
      );
      if (keepRows.isEmpty || dropRows.isEmpty) return false;
      final keep = keepRows.first;
      final drop = dropRows.first;
      final now = nowIso();
      // تفضيل الحقول غير الفارغة من السجل المحذوف.
      final merged = <String, Object?>{
        'phone': '${keep['phone'] ?? ''}'.trim().isNotEmpty
            ? keep['phone']
            : drop['phone'],
        'address': '${keep['address'] ?? ''}'.trim().isNotEmpty
            ? keep['address']
            : drop['address'],
        'note': '${keep['note'] ?? ''}'.trim().isNotEmpty
            ? keep['note']
            : drop['note'],
        'tax_number': '${keep['tax_number'] ?? ''}'.trim().isNotEmpty
            ? keep['tax_number']
            : drop['tax_number'],
        'preferred_currency':
            '${keep['preferred_currency'] ?? ''}'.trim().isNotEmpty
            ? keep['preferred_currency']
            : drop['preferred_currency'],
        'credit_days': ((keep['credit_days'] as num?)?.toInt() ?? 0) > 0
            ? keep['credit_days']
            : drop['credit_days'],
        'default_vat': ((keep['default_vat'] as num?)?.toDouble() ?? 0) > 0
            ? keep['default_vat']
            : drop['default_vat'],
        'updated_at': now,
      };
      // نقل كل مستندات المكرر إلى السجل المرجعي.
      final movedDocs = await txn.update(
        'invoices',
        {'client_name': keepName, 'updated_at': now},
        where: 'client_name = ?',
        whereArgs: [dropName],
      );
      await txn.update(
        'customers',
        merged,
        where: 'id = ?',
        whereArgs: [keepId],
      );
      await txn.delete('customers', where: 'id = ?', whereArgs: [dropId]);
      await _audit(
        txn,
        entity: 'customer',
        action: 'merge',
        id: keepId,
        summary:
            'دمج العميل «$dropName» في «$keepName» — نُقل $movedDocs مستند',
        before: AuditDiff.snapshot(Map<String, Object?>.from(drop)),
        after: AuditDiff.snapshot(merged),
      );
      return true;
    });
  }

  /// دمج صنف مكرر في كتالوج مرجعي (ينقل الأسطر وحركات المخزون
  /// والمشتريات ثم يحذف الصنف المكرر).
  Future<bool> mergeCatalogItems({
    required String keepKey,
    required String dropKey,
  }) async {
    if (keepKey == dropKey || keepKey.isEmpty || dropKey.isEmpty) return false;
    final db = await database;
    return db.transaction((txn) async {
      final keepRows = await txn.query(
        'catalog_items',
        where: 'key = ?',
        whereArgs: [keepKey],
        limit: 1,
      );
      final dropRows = await txn.query(
        'catalog_items',
        where: 'key = ?',
        whereArgs: [dropKey],
        limit: 1,
      );
      if (keepRows.isEmpty || dropRows.isEmpty) return false;
      final keep = keepRows.first;
      final drop = dropRows.first;
      final now = nowIso();
      final merged = <String, Object?>{
        'code': '${keep['code'] ?? ''}'.trim().isNotEmpty
            ? keep['code']
            : drop['code'],
        'unit': '${keep['unit'] ?? ''}'.trim().isNotEmpty
            ? keep['unit']
            : drop['unit'],
        'barcode': '${keep['barcode'] ?? ''}'.trim().isNotEmpty
            ? keep['barcode']
            : drop['barcode'],
        'default_price': (keep['default_price'] as num?) != null
            ? keep['default_price']
            : drop['default_price'],
        'wholesale_price': (keep['wholesale_price'] as num?) != null
            ? keep['wholesale_price']
            : drop['wholesale_price'],
        'avg_cost': (keep['avg_cost'] as num?) != null
            ? keep['avg_cost']
            : drop['avg_cost'],
        'last_cost': (keep['last_cost'] as num?) != null
            ? keep['last_cost']
            : drop['last_cost'],
        'min_stock': ((keep['min_stock'] as num?)?.toDouble() ?? 0) > 0
            ? keep['min_stock']
            : drop['min_stock'],
        'updated_at': now,
      };
      // نقل الأسطر وحركات المخزون والمشتريات.
      await txn.update(
        'invoice_items',
        {'type': '${keep['name'] ?? drop['name']}'},
        where: 'type = ?',
        whereArgs: ['${drop['name'] ?? ''}'],
      );
      await txn.update(
        'stock_movements',
        {'item_key': keepKey, 'item_name': '${keep['name'] ?? drop['name']}'},
        where: 'item_key = ?',
        whereArgs: [dropKey],
      );
      await txn.update(
        'purchase_items',
        {'item_key': keepKey, 'item_name': '${keep['name'] ?? drop['name']}'},
        where: 'item_key = ?',
        whereArgs: [dropKey],
      );
      await txn.update(
        'catalog_items',
        merged,
        where: 'id = ?',
        whereArgs: [keep['id']],
      );
      await txn.delete(
        'catalog_items',
        where: 'id = ?',
        whereArgs: [drop['id']],
      );
      await _audit(
        txn,
        entity: 'catalog',
        action: 'merge',
        id: (keep['id'] as int?) ?? 0,
        summary:
            'دمج الصنف «${drop['name'] ?? dropKey}» في «${keep['name'] ?? keepKey}»',
        before: AuditDiff.snapshot(Map<String, Object?>.from(drop)),
        after: AuditDiff.snapshot(merged),
      );
      return true;
    });
  }

  // ---------- كتالوج الأصناف ----------

  /// كل أصناف الكتالوج المحفوظة.
  Future<List<CatalogItemRecord>> getCatalogItems() async {
    try {
      final db = await database;
      final rows = await db.query('catalog_items', orderBy: 'name');
      return [for (final r in rows) CatalogItemRecord.fromMap(r)];
    } catch (_) {
      return [];
    }
  }

  /// حفظ صنف في الكتالوج (إنشاء أو تحديث بالمفتاح).
  Future<bool> saveCatalogItem(CatalogItemRecord item) =>
      guardWrite(() => _saveCatalogItemRaw(item));

  Future<bool> _saveCatalogItemRaw(CatalogItemRecord item) async {
    try {
      final db = await database;
      final now = nowIso();
      if (item.id == null) {
        final existing = await db.query(
          'catalog_items',
          where: 'key = ?',
          whereArgs: [item.key],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          item.id = existing.first['id'] as int;
        }
      }
      if (item.id == null) {
        await db.insert('catalog_items', item.toMap(nowIso: now));
      } else {
        await db.update(
          'catalog_items',
          item.toMap(nowIso: now),
          where: 'id = ?',
          whereArgs: [item.id],
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// حذف صنف من الكتالوج.
  Future<bool> deleteCatalogItem(int id) =>
      guardWrite(() => _deleteCatalogItemRaw(id));

  Future<bool> _deleteCatalogItemRaw(int id) async {
    try {
      final db = await database;
      await db.delete('catalog_items', where: 'id = ?', whereArgs: [id]);
      return true;
    } catch (_) {
      return false;
    }
  }
}
