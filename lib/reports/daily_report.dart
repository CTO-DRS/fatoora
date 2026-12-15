import 'dart:convert';

import '../commerce/store_time_zone.dart';
import '../models/currency.dart';

/// نمط مصدر مبيعات فترة واحدة في السند.
enum DailySalesMode { manual, records }

/// أصل بند داخل لقطة السند؛ لا يكتب هذا النموذج أي حركة مالية.
class DailyReportSource {
  const DailyReportSource({
    required this.localKey,
    required this.kind,
    required this.description,
    required this.amountMinor,
    required this.sourceAmountMinor,
    this.sourceId,
    this.reference = '',
    this.dateIso = '',
    this.sourceDescription = '',
  });

  /// مفتاح ثابت للبند داخل واجهة المسودة.
  final String localKey;

  /// manual أو invoice أو expense.
  final String kind;
  final int? sourceId;
  final String reference;
  final String dateIso;
  final String description;
  final String sourceDescription;

  /// المبلغ الذي يظهر في السند، بوحدات العملة الصغرى.
  final int amountMinor;

  /// مبلغ السجل الأصلي وقت الاستيراد؛ يظل محفوظاً إذا عُدّل البند في السند.
  final int sourceAmountMinor;

  bool get isEdited =>
      amountMinor != sourceAmountMinor ||
      (sourceDescription.isNotEmpty && description != sourceDescription);

  String get sourceLabel {
    switch (kind) {
      case 'invoice':
        final ref = reference.trim();
        return 'سجلات المبيعات${ref.isEmpty ? '' : ' • $ref'}';
      case 'expense':
        final ref = reference.trim();
        return 'سجل مصروف${ref.isEmpty ? '' : ' • $ref'}${isEdited ? ' • تعديل في السند فقط' : ''}';
      default:
        return 'إدخال يدوي • للسند فقط';
    }
  }

  DailyReportSource copyWith({String? description, int? amountMinor}) =>
      DailyReportSource(
        localKey: localKey,
        kind: kind,
        sourceId: sourceId,
        reference: reference,
        dateIso: dateIso,
        description: description ?? this.description,
        sourceDescription: sourceDescription,
        amountMinor: amountMinor ?? this.amountMinor,
        sourceAmountMinor: sourceAmountMinor,
      );

  Map<String, Object?> toJson() => {
    'local_key': localKey,
    'kind': kind,
    'source_id': sourceId,
    'reference': reference,
    'date_iso': dateIso,
    'description': description,
    'source_description': sourceDescription,
    'amount_minor': amountMinor,
    'source_amount_minor': sourceAmountMinor,
  };

  factory DailyReportSource.fromJson(Object? value) {
    if (value is! Map) throw const FormatException('مصدر السند غير صالح');
    final map = Map<String, Object?>.from(value);
    final amount = _asInt(map['amount_minor']);
    return DailyReportSource(
      localKey: '${map['local_key'] ?? ''}',
      kind: '${map['kind'] ?? 'manual'}',
      sourceId: map['source_id'] == null ? null : _asInt(map['source_id']),
      reference: '${map['reference'] ?? ''}',
      dateIso: '${map['date_iso'] ?? ''}',
      description: '${map['description'] ?? ''}',
      sourceDescription: '${map['source_description'] ?? ''}',
      amountMinor: amount,
      sourceAmountMinor: _asInt(map['source_amount_minor'] ?? amount),
    );
  }
}

/// لقطة مبيعات الأمس أو اليوم؛ إما مبلغ يدوي واحد أو مجموع سجلات مستوردة.
class DailyReportSalesSnapshot {
  const DailyReportSalesSnapshot._({
    required this.mode,
    required this.amountMinor,
    required this.sources,
  });

  factory DailyReportSalesSnapshot.manual(int amountMinor) =>
      DailyReportSalesSnapshot._(
        mode: DailySalesMode.manual,
        amountMinor: amountMinor,
        sources: const [],
      );

  factory DailyReportSalesSnapshot.fromRecords(
    Iterable<DailyReportSource> records,
  ) {
    final unique = <String, DailyReportSource>{};
    for (final item in records) {
      if (item.kind != 'invoice' || item.sourceId == null) {
        throw ArgumentError('مصدر مبيعات غير صالح');
      }
      unique['${item.kind}:${item.sourceId}'] = item;
    }
    final sources = unique.values.toList(growable: false);
    return DailyReportSalesSnapshot._(
      mode: DailySalesMode.records,
      amountMinor: sources.fold(0, (sum, e) => sum + e.amountMinor),
      sources: sources,
    );
  }

  final DailySalesMode mode;
  final int amountMinor;
  final List<DailyReportSource> sources;

  bool get isManual => mode == DailySalesMode.manual;

  String get sourceSummary {
    if (isManual) return 'إدخال يدوي • للسند فقط';
    if (sources.isEmpty) return 'لا توجد سجلات مستوردة';
    final references = sources
        .map((e) => e.reference.trim())
        .where((e) => e.isNotEmpty)
        .take(3)
        .toList();
    final extra = sources.length - references.length;
    final refs = [...references, if (extra > 0) '+ $extra'].join('، ');
    return 'من سجلات المبيعات • ${sources.length} فاتورة${refs.isEmpty ? '' : ' • $refs'}';
  }

  DailyReportSalesSnapshot withManualAmount(int amount) =>
      DailyReportSalesSnapshot.manual(amount);

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'amount_minor': amountMinor,
    'sources': [for (final source in sources) source.toJson()],
  };

  factory DailyReportSalesSnapshot.fromJson(Object? value) {
    if (value is! Map) return DailyReportSalesSnapshot.manual(0);
    final map = Map<String, Object?>.from(value);
    final mode = '${map['mode'] ?? 'manual'}';
    if (mode == DailySalesMode.records.name) {
      final raw = map['sources'];
      final sources = raw is List
          ? raw.map(DailyReportSource.fromJson).toList()
          : const <DailyReportSource>[];
      return DailyReportSalesSnapshot.fromRecords(sources);
    }
    return DailyReportSalesSnapshot.manual(_asInt(map['amount_minor']));
  }
}

/// لقطة سند تقرير يومي محفوظة في قاعدة بيانات المتجر.
class DailyReport {
  const DailyReport({
    this.id,
    required this.storeId,
    required this.storeName,
    required this.reportDateIso,
    required this.currency,
    required this.currencyDecimals,
    required this.timezoneOffsetMinutes,
    required this.timezoneLabel,
    this.timeZoneId = StoreTimeZone.systemId,
    required this.yesterdaySales,
    required this.todaySales,
    required this.expenses,
    required this.createdAtIso,
    required this.updatedAtIso,
  });

  final int? id;
  final String storeId;
  final String storeName;

  /// تاريخ محلي بصيغة yyyy-MM-dd.
  final String reportDateIso;
  final String currency;
  final int currencyDecimals;

  /// إزاحة المنطقة المحلية للجهاز الذي أنشأ السند، بالدقائق عن UTC.
  final int timezoneOffsetMinutes;
  final String timezoneLabel;
  final String timeZoneId;
  final DailyReportSalesSnapshot yesterdaySales;
  final DailyReportSalesSnapshot todaySales;
  final List<DailyReportSource> expenses;
  final String createdAtIso;
  final String updatedAtIso;

  int get salesTotalMinor =>
      yesterdaySales.amountMinor + todaySales.amountMinor;
  int get expensesTotalMinor =>
      expenses.fold(0, (sum, item) => sum + item.amountMinor);
  int get remainingMinor => salesTotalMinor - expensesTotalMinor;
  bool get isDeficit => remainingMinor < 0;

  String get currencyKey => normalizeCurrencyKey(currency);

  void validate() {
    if (storeId.trim().isEmpty) throw ArgumentError('معرّف المتجر مطلوب');
    final dateMatch = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})$',
    ).firstMatch(reportDateIso);
    if (dateMatch == null) {
      throw ArgumentError('تاريخ التقرير غير صالح');
    }
    final year = int.parse(dateMatch.group(1)!);
    final month = int.parse(dateMatch.group(2)!);
    final day = int.parse(dateMatch.group(3)!);
    if (year < 1 ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        day > DateTime.utc(year, month + 1, 0).day) {
      throw ArgumentError('تاريخ التقرير غير صالح');
    }
    if (currency.trim().isEmpty) throw ArgumentError('عملة التقرير مطلوبة');
    if (currencyDecimals < 0 || currencyDecimals > 6) {
      throw ArgumentError('دقة العملة غير صالحة');
    }
    if (!StoreTimeZone.isValid(timeZoneId)) {
      throw ArgumentError('منطقة توقيت التقرير غير صالحة');
    }
    if (yesterdaySales.amountMinor < 0 || todaySales.amountMinor < 0) {
      throw ArgumentError('مبيعات التقرير لا يمكن أن تكون سالبة');
    }
    _validateSales(yesterdaySales);
    _validateSales(todaySales);
    final sourceKeys = <String>{};
    for (final sale in [yesterdaySales, todaySales]) {
      for (final item in sale.sources) {
        final key = '${item.kind}:${item.sourceId}';
        if (!sourceKeys.add(key)) {
          throw ArgumentError('سجل المبيعات محسوب أكثر من مرة');
        }
      }
    }
    final expenseIds = <int>{};
    for (final expense in expenses) {
      if (expense.kind != 'manual' && expense.kind != 'expense') {
        throw ArgumentError('مصدر مصروف غير صالح');
      }
      if (expense.description.trim().isEmpty || expense.amountMinor <= 0) {
        throw ArgumentError('كل مصروف يحتاج وصفاً ومبلغاً موجباً');
      }
      if (expense.kind == 'expense') {
        final id = expense.sourceId;
        if (id == null || !expenseIds.add(id)) {
          throw ArgumentError('سجل المصروف محسوب أكثر من مرة');
        }
      }
    }
  }

  static void _validateSales(DailyReportSalesSnapshot sale) {
    if (sale.mode == DailySalesMode.manual) {
      if (sale.sources.isNotEmpty) {
        throw ArgumentError('لا يمكن جمع الإدخال اليدوي مع سجلات المبيعات');
      }
      return;
    }
    final total = sale.sources.fold(0, (sum, e) => sum + e.amountMinor);
    if (sale.sources.any((e) => e.kind != 'invoice' || e.sourceId == null) ||
        total != sale.amountMinor) {
      throw ArgumentError('مجموع مبيعات السجلات غير متطابق');
    }
  }

  DailyReport copyWith({
    int? id,
    DailyReportSalesSnapshot? yesterdaySales,
    DailyReportSalesSnapshot? todaySales,
    List<DailyReportSource>? expenses,
    String? updatedAtIso,
  }) => DailyReport(
    id: id ?? this.id,
    storeId: storeId,
    storeName: storeName,
    reportDateIso: reportDateIso,
    currency: currency,
    currencyDecimals: currencyDecimals,
    timezoneOffsetMinutes: timezoneOffsetMinutes,
    timezoneLabel: timezoneLabel,
    timeZoneId: timeZoneId,
    yesterdaySales: yesterdaySales ?? this.yesterdaySales,
    todaySales: todaySales ?? this.todaySales,
    expenses: expenses ?? this.expenses,
    createdAtIso: createdAtIso,
    updatedAtIso: updatedAtIso ?? this.updatedAtIso,
  );

  Map<String, Object?> toMap({required String nowIso}) {
    validate();
    return {
      if (id != null) 'id': id,
      'store_id': storeId,
      'store_name': storeName,
      'report_date_iso': reportDateIso,
      'currency': currency.trim(),
      'currency_key': currencyKey,
      'currency_decimals': currencyDecimals,
      'timezone_offset_minutes': timezoneOffsetMinutes,
      'timezone_label': timezoneLabel,
      'timezone_id': timeZoneId,
      'yesterday_mode': yesterdaySales.mode.name,
      'yesterday_amount_minor': yesterdaySales.amountMinor,
      'yesterday_sources_json': jsonEncode(yesterdaySales.toJson()),
      'today_mode': todaySales.mode.name,
      'today_amount_minor': todaySales.amountMinor,
      'today_sources_json': jsonEncode(todaySales.toJson()),
      'expenses_json': jsonEncode([for (final e in expenses) e.toJson()]),
      'sales_total_minor': salesTotalMinor,
      'expenses_total_minor': expensesTotalMinor,
      'remaining_minor': remainingMinor,
      'created_at': createdAtIso.isEmpty ? nowIso : createdAtIso,
      'updated_at': nowIso,
    };
  }

  factory DailyReport.fromMap(Map<String, Object?> map) {
    Object? decode(String key, {Object? fallback}) {
      final raw = map[key];
      if (raw is! String || raw.isEmpty) return fallback;
      try {
        return jsonDecode(raw);
      } catch (_) {
        return fallback;
      }
    }

    final yesterday = DailyReportSalesSnapshot.fromJson(
      decode('yesterday_sources_json'),
    );
    final today = DailyReportSalesSnapshot.fromJson(
      decode('today_sources_json'),
    );
    final rawExpenses = decode('expenses_json', fallback: const []);
    final expenses = rawExpenses is List
        ? rawExpenses.map(DailyReportSource.fromJson).toList(growable: false)
        : const <DailyReportSource>[];
    return DailyReport(
      id: map['id'] == null ? null : _asInt(map['id']),
      storeId: '${map['store_id'] ?? ''}',
      storeName: '${map['store_name'] ?? ''}',
      reportDateIso: '${map['report_date_iso'] ?? ''}',
      currency: '${map['currency'] ?? ''}',
      currencyDecimals: _asInt(map['currency_decimals'] ?? 2),
      timezoneOffsetMinutes: _asInt(map['timezone_offset_minutes']),
      timezoneLabel: '${map['timezone_label'] ?? ''}',
      timeZoneId: StoreTimeZone.normalize(
        '${map['timezone_id'] ?? StoreTimeZone.systemId}',
      ),
      yesterdaySales: yesterday,
      todaySales: today,
      expenses: expenses,
      createdAtIso: '${map['created_at'] ?? ''}',
      updatedAtIso: '${map['updated_at'] ?? ''}',
    );
  }
}

String normalizeCurrencyKey(String value) {
  final normalized = value.trim();
  if (normalized.isEmpty) return '';
  return CurrencyCatalog.find(normalized)?.code ?? normalized.toUpperCase();
}

int currencyDecimalsFor(String currency) =>
    CurrencyCatalog.find(currency)?.decimals ?? 2;

int amountToMinor(num value, int decimals) {
  if (!value.isFinite || value < 0 || decimals < 0 || decimals > 6) {
    throw ArgumentError('المبلغ أو دقة العملة غير صالحة');
  }
  final scale = _scaleFor(decimals);
  final scaled = value * scale;
  if (!scaled.isFinite || scaled > 9007199254740991) {
    throw ArgumentError('المبلغ أكبر من النطاق المدعوم');
  }
  return scaled.round();
}

String formatMinorAmount(int minor, int decimals) {
  if (decimals < 0 || decimals > 6) {
    throw ArgumentError('دقة العملة غير صالحة');
  }
  final absolute = minor.abs();
  final scale = _scaleFor(decimals);
  final whole = (absolute ~/ scale).toString();
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final fraction = decimals == 0
      ? ''
      : '.${(absolute % scale).toString().padLeft(decimals, '0')}';
  return '${minor < 0 ? '-' : ''}$grouped$fraction';
}

int _scaleFor(int decimals) {
  var scale = 1;
  for (var i = 0; i < decimals; i++) {
    scale *= 10;
  }
  return scale;
}

int _asInt(Object? value) => (value as num?)?.toInt() ?? 0;
