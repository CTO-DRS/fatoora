/// خدمة ربط المستندات بمحرك ختم ZATCA المرحلة الثانية — الطبقة النقية
/// بين نموذج التطبيق ومنسّق الختم [ZatcaInvoiceBuilder].
///
/// المسؤولية:
/// - الحكم على أهلية المستند للختم قبل أي عمل (نوع ضريبي، غير مسودة،
///   أصناف وإجمالي موجبان، بيانات بائع مكتملة).
/// - ختم المستند بمفتاح جهازي وUUID ثابت يعاد استخدامه من المستند نفسه.
/// - تحديث نتيجة الإبلاغ على المستند (قراءة النتيجة فقط، لا تعديل مالي).
///
/// منطق الختم نفسه لا يلمس قاعدة البيانات ولا واجهات Flutter ويُختبر
/// نقياً (خزنة الذاكرة)، والحفظ الفعلي يبقى على مسار حفظ المستند المعتاد؛
/// مصانع `ZatcaSecretVault.android()` و`forPlatform()` وحدهما تستوردان قناة المنصة.
library;

import '../models/invoice.dart';
import 'zatca_invoice_builder.dart';
import 'zatca_invoice_xml.dart';
import 'zatca_key_store.dart';
import 'zatca_key_store_android.dart';
import 'zatca_stamp.dart';

/// سبب عدم أهلية المستند للختم (رسالة عربية جاهزة للعرض).
class ZatcaIneligible {
  const ZatcaIneligible(this.message);

  final String message;
}

/// خدمة ختم مستندات التطبيق بمحرك ZATCA.
class ZatcaDocService {
  const ZatcaDocService();

  /// أعلى أنواع المستندات التي تصدر لها فاتورة إلكترونية مبسطة:
  /// فاتورة وإشعار دائن وإشعار مدين.
  static const Set<DocType> stampableTypes = {
    DocType.invoice,
    DocType.creditNote,
    DocType.debitNote,
  };

  /// هل نوع المستند من الأنواع الضريبية المدعومة؟
  static bool isStampableType(DocType type) => stampableTypes.contains(type);

  /// فحص أهلية المستند للختم: يعيد null عند الأهلية، أو سبب العرض.
  static ZatcaIneligible? eligibility(InvoiceDoc doc) {
    if (!isStampableType(doc.docType)) {
      return const ZatcaIneligible(
        'الختم متاح للفواتير والإشعارات الدائنة والمدينة فقط',
      );
    }
    if (doc.isDraft) {
      return const ZatcaIneligible('اعتمد المسودة أولاً قبل ختمها');
    }
    if (doc.itemsCount <= 0) {
      return const ZatcaIneligible('أضف صنفاً واحداً على الأقل قبل الختم');
    }
    if (doc.grandTotal <= 0) {
      return const ZatcaIneligible('إجمالي المستند يجب أن يكون موجباً');
    }
    return null;
  }

  /// هل بيانات البائع مكتملة بما يكفي للختم (اسم ورقم ضريبي)؟
  static ZatcaIneligible? sellerEligibility(ZatcaSeller seller) {
    if (seller.name.trim().isEmpty) {
      return const ZatcaIneligible('أكمل اسم المنشأة في الملف التجاري أولاً');
    }
    final vat = seller.vatNumber.trim();
    if (vat.isEmpty) {
      return const ZatcaIneligible(
        'أكمل الرقم الضريبي للمنشأة في الملف التجاري أولاً',
      );
    }
    if (RegExp(r'^\d{15}$').hasMatch(vat) &&
        (!vat.startsWith('3') || !vat.endsWith('3'))) {
      return const ZatcaIneligible(
        'الرقم الضريبي يجب أن يكون 15 رقماً يبدأ وينتهي بـ3',
      );
    }
    return null;
  }

  /// ختم المستند كاملاً: XML → بصمة → توقيع → ختم → QR.
  ///
  /// [doc] المستند (غير محفوظ التغييرات هنا — الحفظ مسؤولية المستدعي)،
  /// [seller] بيانات البائع، [buyer] بيانات المشتري إن وجد رقم ضريبي أو
  /// اسم صريح، [key] المفتاح الجهازي المخزن، [uuid] معرف ثابت للمستند
  /// (يُولّد مرة واحدة ويُخزن على المستند ليظل عبر إعادة الختم).
  ZatcaStampedInvoice stamp({
    required InvoiceDoc doc,
    required ZatcaSeller seller,
    ZatcaBuyer? buyer,
    required ZatcaKeyMaterial key,
    required String uuid,
  }) {
    final ineligible = eligibility(doc);
    if (ineligible != null) {
      throw StateError(ineligible.message);
    }
    final sellerIssue = sellerEligibility(seller);
    if (sellerIssue != null) {
      throw StateError(sellerIssue.message);
    }
    return const ZatcaInvoiceBuilder().stamp(
      doc: doc,
      seller: seller,
      buyer: buyer,
      uuid: uuid.trim().isEmpty ? zatcaNewUuid() : uuid.trim(),
      key: key,
      issuedAt: doc.date,
    );
  }

  /// تطبيق نتيجة الختم على المستند (كل الحقول المحسوبة مرة واحدة).
  static void applyStampResult(
    InvoiceDoc doc,
    ZatcaStampedInvoice result, {
    required String stampedAtIso,
  }) {
    doc.zatcaUuid = doc.zatcaUuid.trim().isEmpty
        ? _uuidFromXml(result.xml)
        : doc.zatcaUuid;
    doc.zatcaQr = result.qrB64;
    doc.zatcaHash = result.invoiceHashB64;
    doc.zatcaSignature = result.signatureB64;
    doc.zatcaPublicKey = result.publicKeyB64;
    doc.zatcaStamp = result.stampB64;
    doc.zatcaXml = result.xml;
    doc.zatcaStampedAt = stampedAtIso;
    // الختم الجديد يعيد تعيين حالة الإبلاغ — الفاتورة تغيرت محتواها.
    doc.zatcaReportStatus = '';
    doc.zatcaReportAt = '';
  }

  /// استخراج UUID من XML المختوم (الوسم cbc:UUID) لتثبيته على المستند.
  static String _uuidFromXml(String xml) {
    final match = RegExp(
      r'<cbc:UUID>([^<]+)</cbc:UUID>',
    ).firstMatch(xml);
    return match?.group(1) ?? '';
  }

  /// تحديث نتيجة الإبلاغ على المستند.
  static void applyReportResult(InvoiceDoc doc, String status, String atIso) {
    doc.zatcaReportStatus = status.trim();
    doc.zatcaReportAt = atIso;
  }

  /// بناء البائع من حقول الإعدادات.
  static ZatcaSeller sellerFrom({
    required String name,
    required String vatNumber,
    String street = '',
    String buildingNumber = '',
    String plotIdentification = '',
    String district = '',
    String city = '',
    String postalCode = '',
    String region = '',
  }) => ZatcaSeller(
    name: name.trim(),
    vatNumber: vatNumber.trim(),
    street: street.trim(),
    buildingNumber: buildingNumber.trim(),
    plotIdentification: plotIdentification.trim(),
    citySubdivisionName: district.trim(),
    city: city.trim(),
    postalCode: postalCode.trim(),
    countrySubentity: region.trim(),
  );

  /// بناء المشتري من المستند (بلا رقم ضريبي للمستهلك الفرد).
  static ZatcaBuyer? buyerFrom(InvoiceDoc doc) {
    final name = doc.clientName.trim();
    if (name.isEmpty) return null;
    return ZatcaBuyer(name: name);
  }
}

/// تمريرة خزنة موحدة لمادة المفتاح ورمز CSID على القناة المشفرة نفسها،
/// بمفتاحي مزود منفصلين ('zatca' للمفتاح و'zatca_csid' للرمز).
class ZatcaSecretVault {
  ZatcaSecretVault({required ZatcaKeyStore keyStore, required ZatcaKeyStore csidStore})
    : _key = keyStore,
      _csid = csidStore;

  /// التنفيذ الفعلي على Android عبر القناة المشفرة.
  factory ZatcaSecretVault.android() => ZatcaSecretVault(
    keyStore: androidZatcaKeyStore(),
    csidStore: androidZatcaKeyStore(provider: 'zatca_csid'),
  );

  /// الخزنة المناسبة للمنصة الحالية (المرحلة 3 — المخاطرة 9):
  /// القناة المشفرة على Android، وخزنة ملفات مشفرة على الأجهزة المكتبية.
  factory ZatcaSecretVault.forPlatform() => ZatcaSecretVault(
    keyStore: zatcaKeyStoreForPlatform(),
    csidStore: zatcaKeyStoreForPlatform(provider: 'zatca_csid'),
  );

  /// تنفيذ ذاكرة للاختبارات والمحاكاة.
  factory ZatcaSecretVault.inMemory() {
    final keyStore = InMemoryZatcaKeyStore();
    final csidStore = InMemoryZatcaKeyStore();
    return ZatcaSecretVault(keyStore: keyStore, csidStore: csidStore);
  }

  final ZatcaKeyStore _key;
  final ZatcaKeyStore _csid;

  // ---------- مفتاح التوقيع ----------

  Future<bool> hasKey() => _key.has();

  Future<ZatcaKeyMaterial> readKey() async {
    final raw = await _key.read();
    if (raw == null || raw.trim().isEmpty) {
      throw StateError('لا يوجد مفتاح ختم محفوظ — ولّد مفتاحاً جديداً أولاً');
    }
    return ZatcaKeyMaterial.fromJson(raw);
  }

  /// توليد مفتاح P-256 جديد وحفظه في الخزنة المشفرة.
  Future<ZatcaKeyMaterial> generateKey() async {
    final material = ZatcaStamp.generateKeyMaterial();
    await _key.write(material.toJson());
    return material;
  }

  /// استرجاع المفتاح أو توليد أول مفتاح تلقائياً عند الغياب.
  Future<ZatcaKeyMaterial> ensureKey() async {
    if (await _key.has()) return readKey();
    return generateKey();
  }

  Future<void> deleteKey() => _key.delete();

  // ---------- رمز CSID ----------

  Future<bool> hasCsid() => _csid.has();

  Future<String> readCsid() async {
    final raw = await _csid.read();
    if (raw == null || raw.trim().isEmpty) {
      throw StateError('لا يوجد رمز CSID محفوظ — أدخله من إعدادات ZATCA');
    }
    return raw.trim();
  }

  Future<void> writeCsid(String csid) async {
    final value = csid.trim();
    if (value.isEmpty || value.contains('\n') || value.contains('\r')) {
      throw ArgumentError('رمز CSID غير صالح');
    }
    await _csid.write(value);
  }

  Future<void> deleteCsid() => _csid.delete();
}
