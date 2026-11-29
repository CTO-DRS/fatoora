/// كشف المستندات التجارية المحتمل تكرارها دون اتصال أو بيانات خارجية.
/// يعتمد على تقارب اسم العميل والمبلغ وتاريخ المستند، مع منع المقارنة
/// بين عملات أو أنواع مستندات مختلفة لتقليل الإنذارات الخاطئة.
library;

import 'dart:math' as math;

import '../models/invoice.dart';
import 'text_utils.dart';

class DuplicateCandidate {
  const DuplicateCandidate({
    required this.document,
    required this.score,
    required this.amountDifference,
    required this.daysApart,
  });

  final InvoiceDoc document;

  /// درجة ترتيب داخلية من 0 إلى 1، وليست احتمالاً إحصائياً.
  final double score;
  final double amountDifference;
  final int daysApart;
}

class DuplicateDetector {
  DuplicateDetector._();

  /// يعيد أقرب مرشح فقط عند توافق النوع والعملة، وتشابه الاسم >= 0.86،
  /// وفارق المبلغ ضمن 1% (بحد أدنى 5 هللات) والتاريخ ضمن يومين.
  static DuplicateCandidate? findPotentialDuplicate({
    required InvoiceDoc current,
    required Iterable<InvoiceDoc> existing,
  }) {
    if (current.clientName.trim().isEmpty || current.grandTotal <= 0) {
      return null;
    }
    final currentDate = DateTime.tryParse(current.dateIso);
    if (currentDate == null) return null;

    final currentCurrency = current.currency.trim().toUpperCase();
    final amountTolerance = math.max(0.05, current.grandTotal.abs() * 0.01);
    DuplicateCandidate? best;

    for (final candidate in existing) {
      if (candidate.id != null && candidate.id == current.id) continue;
      if (candidate.isDraft || candidate.docStatus == DocStatus.cancelled) {
        continue;
      }
      if (candidate.docType != current.docType ||
          candidate.currency.trim().toUpperCase() != currentCurrency ||
          candidate.clientName.trim().isEmpty ||
          candidate.grandTotal <= 0) {
        continue;
      }

      final clientScore = fuzzyScore(current.clientName, candidate.clientName);
      if (clientScore < 0.86) continue;

      final candidateDate = DateTime.tryParse(candidate.dateIso);
      if (candidateDate == null) continue;
      final currentDay = DateTime.utc(
        currentDate.year,
        currentDate.month,
        currentDate.day,
      );
      final candidateDay = DateTime.utc(
        candidateDate.year,
        candidateDate.month,
        candidateDate.day,
      );
      final daysApart = currentDay.difference(candidateDay).inDays.abs();
      if (daysApart > 2) continue;

      final amountDifference = (current.grandTotal - candidate.grandTotal)
          .abs();
      if (amountDifference > amountTolerance) continue;

      final amountScore = (1 - amountDifference / amountTolerance).clamp(
        0.0,
        1.0,
      );
      final dateScore = 1 - daysApart / 3;
      final score = (clientScore * 0.55 + amountScore * 0.30 + dateScore * 0.15)
          .clamp(0.0, 1.0)
          .toDouble();
      final found = DuplicateCandidate(
        document: candidate,
        score: score,
        amountDifference: amountDifference,
        daysApart: daysApart,
      );
      if (best == null || found.score > best.score) best = found;
    }
    return best;
  }
}
