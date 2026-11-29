import 'dart:convert';

enum InvoiceSyncOperation { upsert, delete }

enum InvoiceSyncOutcome { applied, conflict }

class InvoiceSyncProfile {
  const InvoiceSyncProfile({
    required this.enabled,
    required this.tenantId,
    required this.userId,
    required this.deviceId,
  });

  final bool enabled;
  final String? tenantId;
  final String? userId;
  final String? deviceId;

  factory InvoiceSyncProfile.fromMap(Map<String, Object?> map) =>
      InvoiceSyncProfile(
        enabled: (map['enabled'] as num?)?.toInt() == 1,
        tenantId: map['tenant_id'] as String?,
        userId: map['user_id'] as String?,
        deviceId: map['device_id'] as String?,
      );
}

class InvoiceOutboxChange {
  const InvoiceOutboxChange({
    required this.id,
    required this.tenantId,
    required this.localId,
    required this.entityId,
    required this.operationId,
    required this.operation,
    required this.baseServerVersion,
    required this.payloadJson,
    required this.attemptCount,
  });

  final int id;
  final String tenantId;
  final int localId;
  final String entityId;
  final String operationId;
  final InvoiceSyncOperation operation;
  final int? baseServerVersion;
  final String? payloadJson;
  final int attemptCount;

  Map<String, Object?>? get payload {
    final raw = payloadJson;
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) throw const FormatException('Invalid invoice payload');
    return Map<String, Object?>.from(decoded);
  }

  factory InvoiceOutboxChange.fromMap(Map<String, Object?> map) =>
      InvoiceOutboxChange(
        id: (map['id'] as num).toInt(),
        tenantId: '${map['tenant_id']}',
        localId: (map['local_id'] as num).toInt(),
        entityId: '${map['entity_id']}',
        operationId: '${map['operation_id']}',
        operation: InvoiceSyncOperation.values.firstWhere(
          (value) => value.name == map['operation'],
        ),
        baseServerVersion: (map['base_server_version'] as num?)?.toInt(),
        payloadJson: map['payload_json'] as String?,
        attemptCount: (map['attempt_count'] as num?)?.toInt() ?? 0,
      );
}

class ClaimedInvoiceSyncChange {
  const ClaimedInvoiceSyncChange({required this.profile, required this.change});

  final InvoiceSyncProfile profile;
  final InvoiceOutboxChange change;
}

class InvoiceSyncRequest {
  const InvoiceSyncRequest({
    required this.tenantId,
    required this.userId,
    required this.deviceId,
    required this.entityId,
    required this.operationId,
    required this.operation,
    required this.baseVersion,
    required this.document,
  });

  final String tenantId;
  final String userId;
  final String deviceId;
  final String entityId;
  final String operationId;
  final InvoiceSyncOperation operation;
  final int baseVersion;
  final Map<String, Object?>? document;
}

class InvoiceSyncResult {
  const InvoiceSyncResult._({
    required this.outcome,
    required this.serverVersion,
    this.serverDocument,
  });

  const InvoiceSyncResult.applied({required int serverVersion})
    : this._(outcome: InvoiceSyncOutcome.applied, serverVersion: serverVersion);

  const InvoiceSyncResult.conflict({
    required int serverVersion,
    Map<String, Object?>? serverDocument,
  }) : this._(
         outcome: InvoiceSyncOutcome.conflict,
         serverVersion: serverVersion,
         serverDocument: serverDocument,
       );

  final InvoiceSyncOutcome outcome;
  final int serverVersion;
  final Map<String, Object?>? serverDocument;
}

/// واجهة نقل فقط؛ لا يوجد تنفيذ شبكي أو عميل Supabase في هذه الشريحة.
abstract interface class InvoiceSyncTransport {
  Future<InvoiceSyncResult> apply(InvoiceSyncRequest request);
}
