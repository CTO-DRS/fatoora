import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/intelligence/assistant_engine.dart';
import 'package:fatoora/intelligence/intelligence_engine.dart';
import 'package:fatoora/intelligence/models.dart';
import 'package:fatoora/intelligence/error_guard.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/screens/intelligence_screen.dart';
import 'package:fatoora/services/editor_provider.dart';
import 'package:fatoora/services/intelligence_provider.dart';

class _FakeDbHelper extends Fake implements DbHelper {
  _FakeDbHelper({this.documents = const []});

  final List<InvoiceDoc> documents;
  int saveCalls = 0;

  @override
  Future<List<InvoiceDoc>> getAllInvoices() async => documents;

  @override
  Future<int> saveInvoice(InvoiceDoc doc) async {
    saveCalls++;
    return 42;
  }

  /// مسار الحفظ في EditorProvider.save يلفّ saveInvoice بـ guardWrite؛
  /// نُمرّر العملية مباشرةً دون عدّاد (لا يُختبر القفل هنا).
  @override
  Future<T> guardWrite<T>(Future<T> Function() op) => op();
}

InvoiceDoc _invoice({
  int? id,
  String name = 'عميل تجريبي',
  String date = '2026-06-10',
  String currency = 'ر.س',
  double quantity = 1,
  double price = 100,
  double? cost = 20,
}) => InvoiceDoc(
  id: id,
  docNumber: id == null ? 'FTR-0001' : 'FTR-$id',
  dateIso: date,
  clientName: name,
  currency: currency,
  items: [
    InvoiceItem(
      id: 'item-$id',
      type: 'خدمة',
      quantity: quantity,
      unitPrice: price,
      cost: cost,
    ),
  ],
);

void main() {
  group('تجربة الحفظ الذكي', () {
    test('يمنع خطأ الكمية قبل الكتابة إلى قاعدة البيانات', () async {
      final db = _FakeDbHelper();
      final editor = EditorProvider(
        doc: _invoice(quantity: -1),
        db: db,
        defaultCurrency: 'ر.س',
      );

      final result = await editor.save();

      expect(result.status, EditorSaveStatus.blocked);
      expect(result.messages.any((m) => m.code == 'quantity_outlier'), isTrue);
      expect(db.saveCalls, 0);
    });

    test('يعرض التحذير القابل للتجاوز ولا يحفظ إن رفض المستخدم', () async {
      final db = _FakeDbHelper(
        documents: [_invoice(id: 2, date: '2026-06-01', price: 10)],
      );
      final editor = EditorProvider(
        doc: _invoice(price: 100),
        db: db,
        defaultCurrency: 'ر.س',
      );
      var askedForConfirmation = false;

      final result = await editor.save(
        confirmWarnings: (warnings) async {
          askedForConfirmation = true;
          expect(
            warnings.any((m) => m.severity == GuardSeverity.warning),
            isTrue,
          );
          return false;
        },
      );

      expect(askedForConfirmation, isTrue);
      expect(result.status, EditorSaveStatus.cancelled);
      expect(db.saveCalls, 0);
    });

    test('يحفظ بعد تأكيد التحذير ويحتفظ بنتيجة الفحص', () async {
      final db = _FakeDbHelper(
        documents: [_invoice(id: 3, date: '2026-06-01', price: 10)],
      );
      final editor = EditorProvider(
        doc: _invoice(price: 100),
        db: db,
        defaultCurrency: 'ر.س',
      );

      final result = await editor.save(confirmWarnings: (_) async => true);

      expect(result.status, EditorSaveStatus.saved);
      expect(result.messages.any((m) => m.code == 'price_deviation'), isTrue);
      expect(db.saveCalls, 1);
      expect(editor.doc.id, 42);
    });
  });

  group('تشخيص الذكاء واستعادة المسارات', () {
    test('يمكن إعادة التحليل بعد فشل المحرك دون تغيير البيانات', () {
      var calls = 0;
      final provider = IntelligenceProvider(
        analyzer: (docs) {
          calls++;
          if (calls == 1) throw StateError('failure intentionally injected');
          return IntelligenceEngine.analyze(docs);
        },
      );

      provider.sync(const []);
      expect(provider.analysisError, isNotNull);
      expect(provider.report, isNull);

      provider.retryAnalysis();
      expect(provider.analysisError, isNull);
      expect(provider.report, isNotNull);
      expect(calls, 2);
    });

    test('السؤال السريع التنفيذي يعيد أمراً قابلاً للتنفيذ مرة واحدة', () {
      final provider = IntelligenceProvider();
      final question = AssistantEngine.quickQuestions.firstWhere(
        (item) => item.contains('افتح التقارير'),
      );

      final action = askAssistantQuestionForUi(provider, question);

      expect(action?.type, AssistantActionType.openReports);
      expect(provider.lastAction, isNull);
    });
  });
}
