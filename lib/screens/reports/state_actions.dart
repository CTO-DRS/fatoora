part of '../reports_screen.dart';

/// إجراءات الحالة المشتركة: تحميل حركات الدفتر ومفاتيح إعادة
/// التحميل وأسماء العملاء وفتح شاشات PDF للتقارير.
extension _ReportsStateActions on _ReportsScreenState {
  /// تحميل حركات الدفتر للقوائم المالية — نفس فاصل النطاق الشامل (من، إلى].
  void _refreshStatements(PeriodRange range) {
    final (from, to) = range.bounds(DateTime.now());
    final isAll = range == PeriodRange.all;
    _fsFuture = DbHelper.instance.getJournal(
      fromIso: isAll ? null : from.toIso8601String(),
      toIso: isAll ? null : to.toIso8601String(),
      limit: 50000,
    );
  }

  /// تحميل حركات الدفتر للفترة المختارة — فاصل شامل للنطاق (من، إلى].
  void _refreshTrialBalance(PeriodRange range) {
    final (from, to) = range.bounds(DateTime.now());
    final isAll = range == PeriodRange.all;
    _tbFuture = DbHelper.instance.getJournal(
      fromIso: isAll ? null : from.toIso8601String(),
      toIso: isAll ? null : to.toIso8601String(),
      limit: 50000,
    );
  }

  /// مفاتيح إعادة التحميل: تغير النطاق أو تغير البيانات (دفعات جديدة…).
  String _tbDataKey(List<dynamic> docs) {
    var newest = '';
    for (final d in docs) {
      final u = (d.updatedAtIso ?? '') as String;
      if (u.compareTo(newest) > 0) newest = u;
    }
    return '$_tbRange|$newest';
  }

  List<String> _customerNames(List<dynamic> docs) {
    final out = <String>[];
    for (final d in docs) {
      final n = d.clientName as String;
      if (n.trim().isNotEmpty && !out.contains(n.trim())) out.add(n.trim());
    }
    out.sort();
    return out;
  }

  Future<void> _openPdf(
    Widget screen, {
    required bool errorIf,
    required String emptyMsg,
  }) async {
    if (errorIf) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(emptyMsg)));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }
}
