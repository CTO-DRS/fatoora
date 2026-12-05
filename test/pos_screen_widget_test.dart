/// اختبارات ودجت شاشة الكاشير السريع (المرحلة 3 — المخاطرة 26):
/// تدفق البيع الكامل على قاعدة SQLite حقيقية معزولة (sqflite_common_ffi):
/// شبكة أصناف → سلة → تعديل كمية → ضريبة → دفع نقدي → حفظ فاتورة
/// مدفوعة مع دفعة نقدية → فتح معاينة PDF → إفراغ السلة، وحجب المشاهد
/// فقط عن الإتمام برسالة صلاحية ظاهرة دون أي كتابة.
///
/// عمليات القاعدة الحقيقية تُغلَّف بـ `tester.runAsync` كي تعمل داخل
/// منطقة الاختبارات الزائفة (FakeAsync) دون تجميد.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/payment.dart';
import 'package:fatoora/screens/pdf_preview_screen.dart';
import 'package:fatoora/screens/pos_screen.dart';
import 'package:fatoora/security/access_control.dart';
import 'package:fatoora/services/invoices_provider.dart';
import 'package:fatoora/services/settings_provider.dart';

/// جلسة اختبارية بدور ثابت — المستودع لا يُستدعى لأن load() لا تُستدعى.
class _FixedRoleSession extends AccessSession {
  _FixedRoleSession(this._role)
    : super(
        UsersRepository(
          () => throw UnimplementedError('غير مستخدم في الاختبار'),
        ),
        nowIso: () => '',
      );

  final UserRole _role;

  @override
  UserRole get role => _role;

  @override
  bool get loaded => true;
}

Widget _host({
  required AccessSession session,
  required SettingsProvider settings,
  required InvoicesProvider invoices,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AccessSession>.value(value: session),
      ChangeNotifierProvider<SettingsProvider>.value(value: settings),
      ChangeNotifierProvider<InvoicesProvider>.value(value: invoices),
    ],
    child: const MaterialApp(home: PosScreen()),
  );
}

/// حاوية موارد الاختبار: قاعدة معزولة + مزودات جاهزة.
class _Harness {
  late DbHelper db;
  late SettingsProvider settings;
  late InvoicesProvider provider;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    DbHelper.clearInstanceForTesting();
  });

  var dbSeq = 0;

  Future<DbHelper> freshDb() async {
    dbSeq++;
    final path =
        '${Directory.systemTemp.path}/fatoora_pos_widget_${dbSeq}_'
        '${DateTime.now().microsecondsSinceEpoch}.db';
    return DbHelper.openForTesting(path: path);
  }

  /// تهيئة الموارد داخل runAsync — الإدخال/الإخراج الحقيقي لا يجري في المنطقة الزائفة.
  Future<_Harness> buildHarness(WidgetTester tester) async {
    final h = _Harness();
    await tester.runAsync(() async {
      h.db = await freshDb();
      DbHelper.setInstanceForTesting(h.db);
      await h.db.saveCatalogItem(
        CatalogItemRecord(
          key: 't:سكر-ابيض',
          name: 'سكر أبيض',
          defaultPrice: 5,
          unit: 'كيس',
        ),
      );
      await h.db.saveCatalogItem(
        CatalogItemRecord(
          key: 't:ارز-بسمتي',
          name: 'أرز بسمتي',
          defaultPrice: 12,
          unit: 'كيس',
        ),
      );
      h.settings = SettingsProvider();
      await h.settings.load();
      h.provider = InvoicesProvider(h.db);
      await h.provider.load();
    });
    return h;
  }

  testWidgets(
    'تدفق البيع الكامل: صنف → سلة → ضريبة → دفع نقدي → فاتورة مدفوعة',
    (tester) async {
      final h = await buildHarness(tester);
      final session = _FixedRoleSession(UserRole.owner);

      await tester.pumpWidget(
        _host(session: session, settings: h.settings, invoices: h.provider),
      );
      await tester.pump();

      // 1) شبكة الأصناف تعرض الكتالوج والسلة فارغة.
      expect(find.text('سكر أبيض'), findsOneWidget);
      expect(find.text('أرز بسمتي'), findsOneWidget);
      expect(find.text('السلة فارغة — المس صنفاً لإضافته'), findsOneWidget);

      // 2) لمس صنف يضيفه للسلة، ولمسة ثانية ترفع الكمية.
      await tester.tap(find.text('سكر أبيض'));
      await tester.pump();
      expect(find.text('السلة فارغة — المس صنفاً لإضافته'), findsNothing);
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();

      // 3) تفعيل الضريبة 15% → الإجمالي 5×2×1.15 = 11.50.
      await tester.tap(find.text('ضريبة 15%'));
      await tester.pump();
      expect(find.textContaining('11.50'), findsOneWidget);

      // 4) اسم العميل ثم الدفع النقدي — الحفظ الحقيقي يجري في زمن حقيقي.
      await tester.enterText(
        find.widgetWithText(TextField, 'اسم العميل (اختياري)').first,
        'مؤسسة النور',
      );
      await tester.pump();
      await tester.tap(find.text('نقداً'));
      // runAsync يجري الزمن الحقيقي: اكتمال عمليات SQLite وفتح المعاينة.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // 5) الفاتورة حُفظت مدفوعة بالكامل بدفعة نقدية.
      List<InvoiceDoc> docs = [];
      await tester.runAsync(() async {
        docs = await h.db.getAllInvoices();
      });
      expect(docs.length, 1, reason: 'فاتورة الكاشير حُفظت مرة واحدة');
      final doc = docs.single;
      expect(doc.clientName, 'مؤسسة النور');
      expect(doc.vatRate, 15);
      expect(doc.items.single.quantity, 2);
      expect(doc.items.single.unitPrice, 5);
      expect(doc.paidAmount, closeTo(11.5, 0.001));
      expect(doc.payments.length, 1);
      expect(doc.payments.single.method, PaymentMethod.cash);

      // 6) ملف PDF انفتح للمعاينة والسلة أُفرغت — ضخ إضافي لانتقال المسار.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(PdfPreviewScreen), findsOneWidget);
      expect(find.text('السلة فارغة — المس صنفاً لإضافته'), findsOneWidget);
    },
  );

  testWidgets('المشاهدة فقط محجوب عن إتمام البيع بلا أي كتابة', (tester) async {
    final h = await buildHarness(tester);
    final session = _FixedRoleSession(UserRole.viewer);

    await tester.pumpWidget(
      _host(session: session, settings: h.settings, invoices: h.provider),
    );
    await tester.pump();

    await tester.tap(find.text('سكر أبيض'));
    await tester.pump();
    expect(find.textContaining('5.00'), findsWidgets);
    await tester.tap(find.text('نقداً'));
    await tester.pump();

    expect(find.text('لا تملك صلاحية إنشاء الفواتير'), findsOneWidget);
    var docs = <InvoiceDoc>[];
    await tester.runAsync(() async {
      docs = await h.db.getAllInvoices();
    });
    expect(docs, isEmpty, reason: 'البيع المحجوب لا يترك أي فاتورة');
  });

  testWidgets('البحث يفلتر شبكة الأصناف فوراً', (tester) async {
    final h = await buildHarness(tester);
    final session = _FixedRoleSession(UserRole.owner);

    await tester.pumpWidget(
      _host(session: session, settings: h.settings, invoices: h.provider),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField).first, 'أرز');
    await tester.pump();
    expect(find.text('أرز بسمتي'), findsOneWidget);
    expect(find.text('سكر أبيض'), findsNothing);
  });
}
