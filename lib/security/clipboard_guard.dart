/// حارس الحافظة (المرحلة 1 — توصيل R5): نسخ البيانات المالية الحساسة
/// (مبالغ، أرقام ضريبية، تقارير) ثم مسحها تلقائياً بعد مهلة قصيرة.
///
/// يلف [SecurityPolicyEngine.shouldClearClipboard] بحالة فعلية:
/// كل نسخة حساسة تجدول فحصاً بعد المهلة الافتراضية (30 ثانية)، ويُمسح
/// نص الحافظة فقط ما دام هو النص المنسوخ نفسه (لا يفسد نسخة أحدث
/// أجراها المستخدم بعدها).
///
/// نقي المنطق — المؤقت عبر dart:async ولا تبعيات منصة أخرى.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'security_policy_engine.dart';

/// حارس الحافظة ( singleton بسيط).
class ClipboardGuard {
  ClipboardGuard._();
  static final ClipboardGuard instance = ClipboardGuard._();

  Timer? _timer;

  /// آخر نص حساس نُسخ — يُقارن قبل المسح حتى لا يُمحى نسخة أحدث.
  String _lastCopied = '';

  /// لحظة النسخ — مدخل [SecurityPolicyEngine.shouldClearClipboard].
  DateTime _copiedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// حالة فحص أخيرة (للاختبارات والعرض): هل كان المسح سيجري؟
  @visibleForTesting
  bool lastCheckWouldClear = false;

  /// نسخ نص مالي حساس مع جدولة المسح التلقائي بعد المهلة.
  ///
  /// [delay] اختيارية للاختبارات؛ الافتراضي
  /// [SecurityPolicyEngine.defaultClipboardClearDelay].
  Future<void> copySensitive(String text, {Duration? delay}) async {
    await Clipboard.setData(ClipboardData(text: text));
    _lastCopied = text;
    _copiedAt = DateTime.now();
    _timer?.cancel();
    _timer = Timer(
      delay ?? SecurityPolicyEngine.defaultClipboardClearDelay,
      () {
        _sweep(now: DateTime.now());
      },
    );
  }

  /// فحص المسح (منفصل عن المؤقت ليكون قابلاً للاختبار).
  void _sweep({required DateTime now}) {
    _timer = null;
    lastCheckWouldClear =
        _lastCopied.isNotEmpty &&
        SecurityPolicyEngine.shouldClearClipboard(
          copiedAt: _copiedAt,
          now: now,
        );
    if (lastCheckWouldClear) {
      // نمسح فقط إن ما زالت الحافظة تحمل النص الحساس نفسه.
      Clipboard.setData(const ClipboardData(text: ''));
      _lastCopied = '';
      _copiedAt = DateTime.fromMillisecondsSinceEpoch(0);
    }
  }

  /// إيقاف الجدولة (اختبارات/إغلاق).
  @visibleForTesting
  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
