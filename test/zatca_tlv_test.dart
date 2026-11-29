import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/zatca_tlv.dart';

void main() {
  test('ترميز TLV ثم فكه يعيد الحقول الخمسة', () {
    final b64 = ZatcaTlv.encodeBase64(
      sellerName: 'مؤسسة النور',
      vatNumber: '310122393500003',
      issuedAt: DateTime.utc(2026, 11, 28, 9, 30),
      totalWithVat: 1150,
      vatAmount: 150,
    );
    final m = ZatcaTlv.decodeBase64(b64);
    expect(m[1], 'مؤسسة النور');
    expect(m[2], '310122393500003');
    expect(m[3], '2026-11-28T09:30:00Z');
    expect(m[4], '1150.00');
    expect(m[5], '150.00');
  });

  test('الطول يُحسب بالبايت لا بالأحرف (العربية بايتان)', () {
    final bytes = ZatcaTlv.field(1, 'نور');
    expect(bytes[0], 1);
    expect(bytes[1], 6);
  });

  test('رفض حقل أطول من 255 بايتاً', () {
    expect(() => ZatcaTlv.field(1, 'ن' * 200), throwsArgumentError);
  });

  test('التحقق من الرقم الضريبي وتطبيع الأرقام العربية', () {
    expect(ZatcaTlv.isValidVatNumber('310122393500003'), isTrue);
    expect(ZatcaTlv.isValidVatNumber('123'), isFalse);
    expect(ZatcaTlv.isValidVatNumber('410122393500003'), isFalse);
    expect(ZatcaTlv.normalizeDigits('٣١٠١٢٢٣٩٣٥٠٠٠٠٣'), '310122393500003');
  });
}
