import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/invoice.dart';
import '../services/editor_provider.dart';
import '../services/settings_provider.dart';
import '../zatca/zatca_doc_service.dart';
import '../zatca/zatca_invoice_builder.dart';
import '../zatca/zatca_reporting_client.dart';

/// إجراءات ختم ZATCA وإبلاغ البوابة من شاشة المحرر — كل المنطق هنا
/// لإبقاء المحرر مختصراً، والنمط نفسه: حفظ صريح، موافقة صريحة، وفشل
/// واضح بلا تعديل صامت للبيانات.
abstract final class ZatcaStampActions {
  /// هل يظهر زر الختم لهذا المستند؟ (أنواع ضريبية غير مسودة)
  static bool availableFor(InvoiceDoc doc) =>
      ZatcaDocService.isStampableType(doc.docType) && !doc.isDraft;

  /// نقطة الدخول من شاشة المحرر: تفتح لوحة حالة الختم.
  static Future<void> open(BuildContext context, EditorProvider editor) async {
    final doc = editor.doc;
    final issue = ZatcaDocService.eligibility(doc);
    if (issue != null) {
      _toast(context, issue.message);
      return;
    }
    if (!context.mounted) return;
    if (doc.isZatcaStamped) {
      await _showStampedStatus(context, editor);
    } else {
      await _stampFlow(context, editor);
    }
  }

  // ---------- الختم ----------

  static Future<void> _stampFlow(
    BuildContext context,
    EditorProvider editor,
  ) async {
    final settings = context.read<SettingsProvider>();
    final org = settings.org;
    final seller = ZatcaDocService.sellerFrom(
      name: org.name,
      vatNumber: org.vatNumber,
      street: settings.zatcaStreet,
      buildingNumber: settings.zatcaBuildingNumber,
      plotIdentification: settings.zatcaPlotIdentification,
      district: settings.zatcaDistrict,
      city: settings.zatcaCity,
      postalCode: settings.zatcaPostalCode,
      region: settings.zatcaRegion,
    );
    final sellerIssue = ZatcaDocService.sellerEligibility(seller);
    if (sellerIssue != null) {
      _toast(context, sellerIssue.message);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ختم الفاتورة إلكترونياً؟'),
        content: const Text(
          'يُولّد XML الفاتورة المبسطة وفق UBL 2.1، وتُحسب بصمة SHA-256، '
          'ويُوقّع بمفتاح الجهاز المشفر (ECDSA P-256)، ويُبنى رمز QR بالوسوم '
          'التسعة — كل ذلك محلياً دون إنترنت. يُحفظ الختم مع المستند ويظهر '
          'رمزه في PDF. الإبلاغ للبوابة خطوة منفصلة اختيارية بموافقة صريحة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ختم الآن'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    // حفظ المستند أولاً إن لزم — الختم يثبت على مستند محفوظ.
    if (editor.isNew || editor.isDirty) {
      final saved = await _saveQuietly(context, editor);
      if (!saved || !context.mounted) return;
    }

    final scaffold = ScaffoldMessenger.of(context);
    scaffold.showSnackBar(
      const SnackBar(
        content: Text('جارٍ الختم محلياً…'),
        duration: Duration(seconds: 2),
      ),
    );
    try {
      final vault = ZatcaSecretVault.forPlatform();
      final key = await vault.ensureKey();
      final uuid = editor.doc.zatcaUuid.trim().isEmpty
          ? zatcaNewUuid()
          : editor.doc.zatcaUuid.trim();
      final buyer = ZatcaDocService.buyerFrom(editor.doc);
      final result = const ZatcaDocService().stamp(
        doc: editor.doc,
        seller: seller,
        buyer: buyer,
        key: key,
        uuid: uuid,
      );
      editor.doc.zatcaUuid = uuid;
      ZatcaDocService.applyStampResult(
        editor.doc,
        result,
        stampedAtIso: DateTime.now().toUtc().toIso8601String(),
      );
      // حفظ صامت للنتيجة (فشله لا يفقد الختم — يبقى في الذاكرة).
      final save = await editor.save();
      if (!context.mounted) return;
      if (save.isSaved) {
        await _showStampedStatus(context, editor);
      } else {
        _toast(context, 'تم الختم لكن تعذر حفظه — أعد الحفظ يدوياً');
      }
    } catch (e) {
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تعذر الختم'),
          content: Text('$e'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('حسناً'),
            ),
          ],
        ),
      );
    }
  }

  // ---------- حالة الختم ----------

  static Future<void> _showStampedStatus(
    BuildContext context,
    EditorProvider editor,
  ) async {
    final doc = editor.doc;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حالة ختم ZATCA'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _row('الحالة', doc.isZatcaStamped ? 'مختوم محلياً' : 'غير مختوم'),
              _row(
                'الإبلاغ',
                doc.isZatcaReported
                    ? 'قُبلت في البوابة (REPORTED)'
                    : 'لم يُبلّغ بعد',
              ),
              if (doc.zatcaStampedAt.isNotEmpty)
                _row('وقت الختم', _shortTime(doc.zatcaStampedAt)),
              if (doc.zatcaReportAt.isNotEmpty)
                _row('وقت الإبلاغ', _shortTime(doc.zatcaReportAt)),
              const SizedBox(height: 8),
              const Text(
                'إعادة الختم تعيد توليد XML والبصمة والتوقيع بالمحتوى '
                'الحالي للمستند ويحتفظ بنفس UUID، وتعيد حالة الإبلاغ إلى '
                '«لم يُبلّغ».',
                style: TextStyle(fontSize: 11.5),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إغلاق'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              if (!context.mounted) return;
              await _stampFlow(context, editor);
            },
            child: const Text('إعادة الختم'),
          ),
          FilledButton.icon(
            onPressed: doc.zatcaXml.isEmpty
                ? null
                : () async {
                    Navigator.pop(dialogContext);
                    if (!context.mounted) return;
                    await _reportFlow(context, editor);
                  },
            icon: const Icon(Icons.cloud_upload_outlined, size: 18),
            label: Text(doc.isZatcaReported ? 'إبلاغ مجدد' : 'إبلاغ البوابة'),
          ),
        ],
      ),
    );
  }

  // ---------- الإبلاغ ----------

  static Future<void> _reportFlow(
    BuildContext context,
    EditorProvider editor,
  ) async {
    final doc = editor.doc;
    if (doc.zatcaXml.isEmpty || doc.zatcaUuid.isEmpty) {
      _toast(context, 'اختم المستند أولاً قبل الإبلاغ');
      return;
    }
    final settings = context.read<SettingsProvider>();
    final environmentLabel = switch (settings.zatcaEnvironment) {
      'compliance' => 'بيئة الامتثال (تجريبية)',
      'simulation' => 'بيئة المحاكاة',
      'production' => 'بيئة الإنتاج الرسمية',
      _ => settings.zatcaEnvironment,
    };
    var approved = false;
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('إبلاغ بوابة فاتورة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('البيئة المختارة: $environmentLabel'),
              const SizedBox(height: 4),
              const Text(
                'سيُرسل XML الفاتورة وبصمتها ومعرفها إلى هيئة الزكاة والضريبة '
                'والجمارك عبر HTTPS. لا يُرسل شيء آخر، ولا يتصل التطبيق بأي '
                'خدمة خارجية غير البوابة المختارة.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                value: approved,
                onChanged: (v) => setDialogState(() => approved = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'أوافق صراحةً على إرسال هذه الفاتورة للبوابة',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: approved
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: const Text('إبلاغ الآن'),
            ),
          ],
        ),
      ),
    );
    if (go != true || !context.mounted) return;

    final scaffold = ScaffoldMessenger.of(context);
    scaffold.showSnackBar(
      const SnackBar(
        content: Text('جارٍ الإبلاغ للبوابة…'),
        duration: Duration(seconds: 3),
      ),
    );
    try {
      final vault = ZatcaSecretVault.forPlatform();
      final csid = await vault.readCsid();
      final client = ZatcaReportingClient();
      final result = await client.report(
        environment: _environment(settings.zatcaEnvironment),
        csid: csid,
        invoiceHashB64: doc.zatcaHash,
        uuid: doc.zatcaUuid,
        xml: doc.zatcaXml,
        userApproved: true,
      );
      ZatcaDocService.applyReportResult(
        editor.doc,
        result.status,
        DateTime.now().toUtc().toIso8601String(),
      );
      await editor.save();
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            result.accepted
                ? 'قُبلت الفاتورة في البوابة'
                : 'لم تقبل البوابة الفاتورة',
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _row('الحالة', result.status),
                _row('رمز HTTP', '${result.httpStatus}'),
                if (result.warnings.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  const Text('تحذيرات:'),
                  for (final w in result.warnings)
                    Text('• $w', style: const TextStyle(fontSize: 12)),
                ],
                if (result.errors.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  const Text('أخطاء:'),
                  for (final er in result.errors)
                    Text('• $er', style: const TextStyle(fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('حسناً'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تعذر الإبلاغ'),
          content: Text('$e'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('حسناً'),
            ),
          ],
        ),
      );
    }
  }

  // ---------- أدوات ----------

  static ZatcaEnvironment _environment(String value) => switch (value) {
    'simulation' => ZatcaEnvironment.simulation,
    'production' => ZatcaEnvironment.production,
    _ => ZatcaEnvironment.compliance,
  };

  static String _shortTime(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    return DateFormat('yyyy-MM-dd HH:mm').format(d.toLocal());
  }

  static Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
          ),
        ),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 12.5))),
      ],
    ),
  );

  /// حفظ قبل الختم: يمر بالحارس الاعتيادي بلا تجاوز صامت — إن احتاج
  /// المستند تأكيد تحذيرات يُطلب من المستخدم حفظه يدوياً أولاً.
  static Future<bool> _saveQuietly(
    BuildContext context,
    EditorProvider editor,
  ) async {
    final result = await editor.save();
    if (result.isSaved) return true;
    if (result.status == EditorSaveStatus.confirmationRequired) {
      if (context.mounted) {
        _toast(
          context,
          'راجع تنبيهات المستند واحفظه من زر الحفظ أولاً، ثم أختم',
        );
      }
      return false;
    }
    if (context.mounted) {
      _toast(context, 'تعذر حفظ المستند — لم يُختم');
    }
    return false;
  }

  static void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}
