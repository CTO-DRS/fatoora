/// عميل الإبلاغ (Reporting) للفواتير المبسطة إلى بوابة فاتورة — هيئة
/// الزكاة والضريبة والجمارك، المرحلة الثانية.
///
/// قواعد صارمة:
/// - لا يبدأ أي طلب خارجي دون موافقة صريحة ([userApproved]) لكل عملية —
///   الفلسفة نفسها لخدمة الذكاء السحابي.
/// - رمز CSID يُقرأ من الخزنة المشفرة ولا يُسجل في أي مكان.
/// - نقل HTTPS مجرد ([ZatcaHttpTransport]) قابل للمحاكاة في الاختبارات،
///   والتنفيذ الفعلي يرفض إعادة التوجيه حتى لا تتسرب ترويسات الاعتماد.
/// - لا يعدل بيانات الفاتورة؛ الإبلاغ إرسال فقط وقراءة النتيجة.
///
/// روابط البيئات وفق التوثيق العام لبوابة مطوري فاتورة (الشريحة الحالية):
///   compliance:  gw-fatura.zatca.gov.sa/e-invoicing/developer-portal/simplified_invoices/report
///   simulation:  gw-fatura.zatca.gov.sa/e-invoicing/core/simplified_invoices/report
///   production:  gw.zatca.gov.sa/e-invoicing/core/simplified_invoices/reporting
/// تُتحقق الروابط النهائية عند الربط الفعلي مع الشهادة الرسمية (CSID).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// بيئة بوابة فاتورة.
enum ZatcaEnvironment { compliance, simulation, production }

extension ZatcaEnvironmentX on ZatcaEnvironment {
  /// رابط الإبلاغ للفواتير المبسطة في هذه البيئة.
  Uri reportUri() => switch (this) {
    ZatcaEnvironment.compliance => Uri.https(
      'gw-fatura.zatca.gov.sa',
      '/e-invoicing/developer-portal/simplified_invoices/report',
    ),
    ZatcaEnvironment.simulation => Uri.https(
      'gw-fatura.zatca.gov.sa',
      '/e-invoicing/core/simplified_invoices/report',
    ),
    ZatcaEnvironment.production => Uri.https(
      'gw.zatca.gov.sa',
      '/e-invoicing/core/simplified_invoices/reporting',
    ),
  };

  /// الاسم العربي المعروض.
  String get arabicName => switch (this) {
    ZatcaEnvironment.compliance => 'بيئة الامتثال (تجريبية)',
    ZatcaEnvironment.simulation => 'بيئة المحاكاة',
    ZatcaEnvironment.production => 'بيئة الإنتاج الرسمية',
  };
}

/// استجابة HTTP مجردة.
class ZatcaHttpResponse {
  const ZatcaHttpResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

/// واجهة النقل المجردة.
abstract interface class ZatcaHttpTransport {
  Future<ZatcaHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  });
}

/// نقل HTTPS فعلي محدود المهلة والحجم، بلا إعادة توجيه.
class IoZatcaHttpTransport implements ZatcaHttpTransport {
  const IoZatcaHttpTransport();

  static const int _maxResponseBytes = 1024 * 1024;

  @override
  Future<ZatcaHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(seconds: 15);
    try {
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 15));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      for (final entry in headers.entries) {
        request.headers.set(entry.key, entry.value);
      }
      request.write(body);
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.contentLength > _maxResponseBytes) {
        throw const ZatcaReportingException(
          'استجابة البوابة أكبر من الحد المسموح',
        );
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        if (bytes.length + chunk.length > _maxResponseBytes) {
          throw const ZatcaReportingException(
            'استجابة البوابة أكبر من الحد المسموح',
          );
        }
        bytes.addAll(chunk);
      }
      return ZatcaHttpResponse(
        statusCode: response.statusCode,
        body: utf8.decode(bytes, allowMalformed: true),
      );
    } on TimeoutException {
      throw const ZatcaReportingException('انتهت مهلة الاتصال بالبوابة');
    } on ZatcaReportingException {
      rethrow;
    } catch (_) {
      throw const ZatcaReportingException('تعذر الاتصال ببوابة فاتورة');
    } finally {
      client.close(force: true);
    }
  }
}

/// استثناء الإبلاغ.
class ZatcaReportingException implements Exception {
  const ZatcaReportingException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// نتيجة الإبلاغ بعد التحليل.
class ZatcaReportResult {
  const ZatcaReportResult({
    required this.httpStatus,
    required this.status,
    this.warnings = const [],
    this.errors = const [],
  });

  /// رمز HTTP.
  final int httpStatus;

  /// حالة البوابة (مثل REPORTED / NOT_REPORTED).
  final String status;

  /// تحذيرات التحقق إن وجدت.
  final List<String> warnings;

  /// أخطاء التحقق إن وجدت.
  final List<String> errors;

  /// هل القبول ناجح (REPORTED/CLEARED)؟
  bool get accepted => status == 'REPORTED' || status == 'CLEARED';
}

/// عميل الإبلاغ للفواتير المبسطة.
class ZatcaReportingClient {
  ZatcaReportingClient({ZatcaHttpTransport? transport})
    : _transport = transport ?? const IoZatcaHttpTransport();

  final ZatcaHttpTransport _transport;

  /// يبلّغ فاتورة مبسطة. [csid] الرمز الثنائي الآمن من بوابة فاتورة،
  /// [xml] الـXML الكامل، [invoiceHashB64] بصمة الـXML، [uuid] معرف
  /// الفاتورة. [userApproved] إلزامي لكل عملية.
  Future<ZatcaReportResult> report({
    required ZatcaEnvironment environment,
    required String csid,
    required String invoiceHashB64,
    required String uuid,
    required String xml,
    required bool userApproved,
  }) async {
    if (!userApproved) {
      throw const ZatcaReportingException(
        'يلزم إذن صريح قبل الإرسال إلى بوابة الهيئة',
      );
    }
    final token = csid.trim();
    if (token.isEmpty || token.contains('\n') || token.contains('\r')) {
      throw const ZatcaReportingException('رمز CSID غير صالح؛ أعد إدخاله');
    }
    if (invoiceHashB64.trim().isEmpty || xml.trim().isEmpty) {
      throw const ZatcaReportingException('بيانات الفاتورة غير مكتملة');
    }

    final body = jsonEncode({
      'invoiceHash': invoiceHashB64.trim(),
      'uuid': uuid.trim(),
      'invoice': base64Encode(utf8.encode(xml)),
    });
    final headers = <String, String>{
      'Authorization': 'Bearer $token',
      'Accept-Version': 'V2',
      'Accept-Language': 'en',
    };

    final response = await _transport.post(
      environment.reportUri(),
      headers: headers,
      body: body,
    );
    final decoded = _decodeJson(response.body);
    return _parseResult(response.statusCode, decoded);
  }

  Object? _decodeJson(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      throw const ZatcaReportingException(
        'استجابة غير مفهومة من البوابة — تحقق من البيئة ورمز CSID',
      );
    }
  }

  ZatcaReportResult _parseResult(int httpStatus, Object? decoded) {
    if (decoded is! Map<String, dynamic>) {
      throw const ZatcaReportingException('استجابة البوابة بلا تفاصيل');
    }
    final status = '${decoded['status'] ?? ''}'.trim().toUpperCase();
    final warnings = _validationMessages(decoded, 'warning');
    final errors = _validationMessages(decoded, 'error');
    return ZatcaReportResult(
      httpStatus: httpStatus,
      status: status.isEmpty ? 'UNKNOWN' : status,
      warnings: warnings,
      errors: errors,
    );
  }

  List<String> _validationMessages(Map<String, dynamic> decoded, String kind) {
    final validation = decoded['validationResults'];
    if (validation is! Map<String, dynamic>) return const [];
    final list = validation['${kind}s'];
    if (list is! List) return const [];
    final messages = <String>[];
    for (final item in list) {
      if (item is Map<String, dynamic>) {
        final code = '${item['code'] ?? ''}'.trim();
        final type = '${item['type'] ?? ''}'.trim();
        final msg = '${item['message'] ?? ''}'.trim();
        final line = [
          if (code.isNotEmpty) code,
          if (type.isNotEmpty) type,
          if (msg.isNotEmpty) msg,
        ].join(' — ');
        if (line.isNotEmpty) messages.add(line);
      }
    }
    return messages;
  }
}
