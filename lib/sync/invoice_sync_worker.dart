import 'dart:async';

import '../database/db_helper.dart';
import 'invoice_sync_models.dart';

/// عامل قابل للحقن والاختبار. يحتاج التطبيق مستقبلًا إلى تمرير مصدر اتصال
/// وتنفيذ transport بعد موافقة المستخدم وربط Supabase؛ لا ينشئ اتصالًا بنفسه.
class InvoiceSyncWorker {
  InvoiceSyncWorker({
    required DbHelper database,
    required InvoiceSyncTransport transport,
  }) : _database = database,
       _transport = transport;

  final DbHelper _database;
  final InvoiceSyncTransport _transport;
  StreamSubscription<bool>? _connectivitySubscription;
  Timer? _retryTimer;
  Completer<void>? _drainCompletion;
  bool _online = false;
  bool _draining = false;
  bool _rerunRequested = false;
  bool _closed = false;

  /// يستمع لتغير الاتصال. قيمة true بعد false تستأنف الطابور تلقائيًا.
  Future<void> start(Stream<bool> connectivity) async {
    if (_closed) throw StateError('تم إغلاق عامل المزامنة.');
    if (_connectivitySubscription != null) return;
    await _database.recoverInvoiceSyncClaims();
    _connectivitySubscription = connectivity.listen(
      (connected) {
        final reconnected = connected && !_online;
        _online = connected;
        if (reconnected) unawaited(kick());
      },
      onError: (Object _) {
        _online = false;
      },
    );
  }

  /// يُستدعى أيضًا بعد حفظ محلي جديد بينما الاتصال متاح.
  Future<void> kick() async {
    if (!_online || _closed) return;
    if (_draining) {
      _rerunRequested = true;
      return;
    }
    _draining = true;
    final drainCompletion = Completer<void>();
    _drainCompletion = drainCompletion;
    try {
      while (_online && !_closed) {
        final claimed = await _database.claimNextInvoiceSyncChange();
        if (claimed == null) break;
        final change = claimed.change;
        try {
          final result = await _transport.apply(
            InvoiceSyncRequest(
              tenantId: claimed.profile.tenantId!,
              userId: claimed.profile.userId!,
              deviceId: claimed.profile.deviceId!,
              entityId: change.entityId,
              operationId: change.operationId,
              operation: change.operation,
              baseVersion: change.baseServerVersion ?? 0,
              document: change.payload,
            ),
          );
          if (result.outcome == InvoiceSyncOutcome.applied) {
            await _database.completeInvoiceSyncChange(
              change,
              serverVersion: result.serverVersion,
            );
          } else {
            await _database.recordInvoiceSyncConflict(
              change.id,
              serverVersion: result.serverVersion,
              serverDocument: result.serverDocument,
            );
          }
        } catch (_) {
          // لا نخزن نص استثناء HTTP قد يحتوي تفاصيل اعتماد/بيانات حساسة.
          final exponent = (change.attemptCount - 1).clamp(0, 12).toInt();
          final delaySeconds = (1 << exponent).clamp(1, 3600).toInt();
          final retryDelay = Duration(seconds: delaySeconds);
          await _database.retryInvoiceSyncChange(
            change.id,
            safeErrorCode: 'transport_error',
            nextAttemptAt: DateTime.now().add(retryDelay),
          );
          _scheduleRetry(retryDelay);
          break;
        }
      }
    } finally {
      _draining = false;
      if (identical(_drainCompletion, drainCompletion)) {
        _drainCompletion = null;
      }
      if (!drainCompletion.isCompleted) drainCompletion.complete();
      if (_rerunRequested && _online && !_closed) {
        _rerunRequested = false;
        unawaited(kick());
      }
    }
  }

  void _scheduleRetry(Duration delay) {
    _retryTimer?.cancel();
    if (_closed) return;
    _retryTimer = Timer(delay + const Duration(milliseconds: 50), () {
      _retryTimer = null;
      if (_online && !_closed) unawaited(kick());
    });
  }

  Future<void> close() async {
    _closed = true;
    _online = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    await _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
    await _drainCompletion?.future;
  }
}
