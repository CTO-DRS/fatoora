/// خزنة مفتاح توقيع ZATCA. المبدأ نفس خزنة مفاتيح الذكاء السحابي:
/// لا تخزين نصي صريح للمفتاح الخاص في أي ملف أو SharedPreferences مكشوف.
///
/// الواجهة نقية (بلا Flutter) لتُختبر بمحاكاة، والتنفيذ الفعلي على Android
/// يستخدم القناة المشفرة AES-GCM بمفتاح غير قابل للتصدير داخل Android
/// Keystore — القناة نفسها التي تخدم مفاتيح الذكاء السحابي مع مفتاح
/// مزود مختلف (zatca)، دون أي تعديل على كود أندرويد.
library;

/// واجهة خزنة مفتاح ZATCA (سلسلة JSON لمادة المفتاح).
abstract interface class ZatcaKeyStore {
  Future<void> write(String keyMaterialJson);
  Future<String?> read();
  Future<bool> has();
  Future<void> delete();
}

/// خزنة ذاكرة للاختبارات والمحاكاة.
class InMemoryZatcaKeyStore implements ZatcaKeyStore {
  String? _value;

  @override
  Future<void> write(String keyMaterialJson) async {
    _value = keyMaterialJson;
  }

  @override
  Future<String?> read() async => _value;

  @override
  Future<bool> has() async => _value != null;

  @override
  Future<void> delete() async {
    _value = null;
  }
}
