/// مولّد سيناريوهات تدريب موسّع (البند 14 — تحسينات واجهة).
///
/// يبني سيناريوهات تدريبية إضافية تكمّل `DemoDataBuilder` الأساسي:
/// - **مبيعات موسمية**: فواتير بكميات كبيرة في فترة قصيرة (اختبار الذروة).
/// - **عملاء VIP**: 3-5 عملاء بحركات كثيفة وأرصدة كبيرة.
/// - **مخزون منخفض**: أصناف قاربت حد النقص لاختبار التنبيهات.
/// - **عملات متعددة**: فواتير بعملات مختلفة (ر.س/$/درهم) لاختبار التقارير.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل عن الواجهة.
library;

import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../models/payment.dart';

/// نوع السيناريو التدريبي.
enum TrainingScenario {
  /// مبيعات موسمية — كميات كبيرة في فترة قصيرة.
  seasonal,

  /// عملاء VIP — حركات كثيفة وأرصدة كبيرة.
  vipClients,

  /// مخزون منخفض — أصناف قاربت حد النقص.
  lowStock,

  /// عملات متعددة — فواتير بعملات مختلفة.
  multiCurrency,

  /// سيناريو شامل — كل ما سبق.
  comprehensive,
}

extension TrainingScenarioX on TrainingScenario {
  String get label => switch (this) {
    TrainingScenario.seasonal => 'مبيعات موسمية',
    TrainingScenario.vipClients => 'عملاء VIP',
    TrainingScenario.lowStock => 'مخزون منخفض',
    TrainingScenario.multiCurrency => 'عملات متعددة',
    TrainingScenario.comprehensive => 'سيناريو شامل',
  };

  String get description => switch (this) {
    TrainingScenario.seasonal =>
      'فواتير بكميات كبيرة في فترة قصيرة — '
          'لاختبار تحليل الذروة وأداء التقارير.',
    TrainingScenario.vipClients =>
      '3-5 عملاء بحركات كثيفة وأرصدة كبيرة — '
          'لاختبار كشوف الحساب وأعمار الديون.',
    TrainingScenario.lowStock =>
      'أصناف قاربت حد النقص — لاختبار '
          'تنبيهات المخزون وإعادة الطلب.',
    TrainingScenario.multiCurrency =>
      'فواتير بعملات مختلفة (ر.س/دولار/درهم) — '
          'لاختبار فصل العملات في التقارير.',
    TrainingScenario.comprehensive =>
      'كل السيناريوهات أعلاه في بيانات '
          'واحدة غنية — لاختبار شامل.',
  };
}

/// مواصفة سيناريو تدريبي.
class TrainingScenarioSpec {
  const TrainingScenarioSpec({
    required this.scenario,
    required this.docCount,
    required this.clientCount,
    required this.itemCount,
  });

  final TrainingScenario scenario;
  final int docCount;
  final int clientCount;
  final int itemCount;
}

/// مولّد السيناريوهات التدريبية (نقي، قابل للاختبار).
class TrainingScenarioBuilder {
  TrainingScenarioBuilder._();

  /// يبني مواصفات السيناريو المختار.
  static TrainingScenarioSpec specFor(TrainingScenario scenario) {
    switch (scenario) {
      case TrainingScenario.seasonal:
        return const TrainingScenarioSpec(
          scenario: TrainingScenario.seasonal,
          docCount: 20,
          clientCount: 8,
          itemCount: 6,
        );
      case TrainingScenario.vipClients:
        return const TrainingScenarioSpec(
          scenario: TrainingScenario.vipClients,
          docCount: 15,
          clientCount: 5,
          itemCount: 8,
        );
      case TrainingScenario.lowStock:
        return const TrainingScenarioSpec(
          scenario: TrainingScenario.lowStock,
          docCount: 8,
          clientCount: 6,
          itemCount: 10,
        );
      case TrainingScenario.multiCurrency:
        return const TrainingScenarioSpec(
          scenario: TrainingScenario.multiCurrency,
          docCount: 12,
          clientCount: 6,
          itemCount: 5,
        );
      case TrainingScenario.comprehensive:
        return const TrainingScenarioSpec(
          scenario: TrainingScenario.comprehensive,
          docCount: 30,
          clientCount: 10,
          itemCount: 12,
        );
    }
  }

  /// يبني عملاء سيناريو معين.
  static List<String> clientsFor(TrainingScenario scenario) {
    switch (scenario) {
      case TrainingScenario.seasonal:
        return [
          'عميل موسمي 1',
          'عميل موسمي 2',
          'عميل موسمي 3',
          'عميل موسمي 4',
          'عميل موسمي 5',
          'عميل موسمي 6',
          'عميل موسمي 7',
          'عميل موسمي 8',
        ];
      case TrainingScenario.vipClients:
        return [
          'VIP - مؤسسة النخيل',
          'VIP - شركة الريادة',
          'VIP - مجموعة الأمل',
          'VIP - متاجر الواحة',
          'VIP - مؤسسة الفجر',
        ];
      case TrainingScenario.lowStock:
        return [
          'عميل نقدي 1',
          'عميل نقدي 2',
          'عميل نقدي 3',
          'عميل نقدي 4',
          'عميل نقدي 5',
          'عميل نقدي 6',
        ];
      case TrainingScenario.multiCurrency:
        return [
          'عميل ر.س',
          'عميل دولار',
          'عميل درهم',
          'عميل يورو',
          'عميل جنيه',
          'عميل ريال قطري',
        ];
      case TrainingScenario.comprehensive:
        return [
          ...clientsFor(TrainingScenario.vipClients),
          ...clientsFor(TrainingScenario.multiCurrency).take(5),
        ];
    }
  }

  /// يبني عملات السيناريو.
  static List<String> currenciesFor(TrainingScenario scenario) {
    switch (scenario) {
      case TrainingScenario.multiCurrency:
        return ['ر.س', '\$', 'درهم', 'يورو', 'جنيه', 'ريال قطري'];
      case TrainingScenario.comprehensive:
        return ['ر.س', '\$', 'درهم'];
      default:
        return ['ر.س'];
    }
  }

  /// يبني أصناف السيناريو.
  static List<String> itemsFor(TrainingScenario scenario) {
    switch (scenario) {
      case TrainingScenario.seasonal:
        return ['تمر', 'قهوة', 'شاي', 'ماء', 'عصير', 'حلى'];
      case TrainingScenario.vipClients:
        return [
          'بضاعة فاخرة 1',
          'بضاعة فاخرة 2',
          'بضاعة فاخرة 3',
          'بضاعة فاخرة 4',
          'بضاعة فاخرة 5',
          'بضاعة فاخرة 6',
          'بضاعة فاخرة 7',
          'بضاعة فاخرة 8',
        ];
      case TrainingScenario.lowStock:
        return [
          'صنف حرج 1',
          'صنف حرج 2',
          'صنف حرج 3',
          'صنف حرج 4',
          'صنف حرج 5',
          'صنف حرج 6',
          'صنف حرج 7',
          'صنف حرج 8',
          'صنف حرج 9',
          'صنف حرج 10',
        ];
      case TrainingScenario.multiCurrency:
        return [
          'صنف متعدد 1',
          'صنف متعدد 2',
          'صنف متعدد 3',
          'صنف متعدد 4',
          'صنف متعدد 5',
        ];
      case TrainingScenario.comprehensive:
        return [
          ...itemsFor(TrainingScenario.seasonal),
          ...itemsFor(TrainingScenario.vipClients).take(4),
          ...itemsFor(TrainingScenario.lowStock).take(2),
        ];
    }
  }

  /// يبني فاتورة تجريبية لسيناريو معين.
  ///
  /// [scenario] نوع السيناريو. [index] فهرس الفاتورة (0-based).
  /// [now] المرجع الزمني. [prefix] بادئة رقم المستند (مثل 'T-').
  static InvoiceDoc buildDoc(
    TrainingScenario scenario,
    int index, {
    DateTime? now,
    String prefix = 'T-',
  }) {
    final at = now ?? DateTime.now();
    final clients = clientsFor(scenario);
    final items = itemsFor(scenario);
    final currencies = currenciesFor(scenario);

    final client = clients[index % clients.length];
    final itemName = items[index % items.length];
    final currency = currencies[index % currencies.length];
    final dayOffset = index % 30; // آخر 30 يوماً.

    // كميات حسب السيناريو.
    final qty = scenario == TrainingScenario.seasonal
        ? 10.0 +
              (index % 20) // كميات كبيرة للموسم.
        : 1.0 + (index % 5);

    // أسعار حسب العملة.
    final price = currency == 'ر.س'
        ? 50.0 + (index % 10) * 10
        : currency == '\$'
        ? 15.0 + (index % 5) * 5
        : 20.0 + (index % 8) * 3;

    // مدفوع جزئي لبعض الفواتير (اختبار الآجل).
    final paid = index % 3 == 0 ? price * qty * 0.5 : price * qty;

    return InvoiceDoc(
      docNumber:
          '$prefix${scenario.name.toUpperCase()}-${index.toString().padLeft(4, '0')}',
      docType: DocType.invoice,
      dateIso: at.subtract(Duration(days: dayOffset)).toIso8601String(),
      clientName: client,
      currency: currency,
      paidAmount: paid,
      vatRate: 15,
      items: [
        InvoiceItem(
          id: 'item-$index',
          code: 'D-${index.toString().padLeft(3, '0')}',
          type: itemName,
          quantity: qty,
          unitPrice: price,
          unit: 'حبة',
        ),
      ],
      payments: [
        PaymentRecord(
          amount: paid,
          dateIso: at.subtract(Duration(days: dayOffset)).toIso8601String(),
          method: PaymentMethod.cash,
        ),
      ],
      docStatus: DocStatus.approved,
      createdAtIso: at.subtract(Duration(days: dayOffset)).toIso8601String(),
      updatedAtIso: at.subtract(Duration(days: dayOffset)).toIso8601String(),
    );
  }

  /// يبني قائمة فواتير لسيناريو كامل.
  static List<InvoiceDoc> buildDocs(
    TrainingScenario scenario, {
    DateTime? now,
    String prefix = 'T-',
  }) {
    final spec = specFor(scenario);
    return [
      for (var i = 0; i < spec.docCount; i++)
        buildDoc(scenario, i, now: now, prefix: prefix),
    ];
  }
}
