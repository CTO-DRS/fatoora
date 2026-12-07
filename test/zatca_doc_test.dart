import 'package:fatoora/scanning/document_kind.dart';
import 'package:fatoora/scanning/zatca_qr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ZATCA: ترميز ثم فك يعيد الحقول بما فيها العربي', () {
    final q = ZatcaQr.encode(
      seller: 'شركة النور للتجارة',
      vatNumber: '310122393500003',
      timestamp: '2026-12-01T10:30:00Z',
      total: '115.00',
      vat: '15.00',
    );
    final d = ZatcaQr.decode(q)!;
    expect(d.seller, 'شركة النور للتجارة');
    expect(d.vatNumber, '310122393500003');
    expect(d.dateIso, '2026-12-01');
    expect(d.total, 115);
    expect(d.vat, 15);
    expect(d.vatNumberLooksValid, isTrue);
    expect(d.amountsConsistent, isTrue);
  });

  test('ZATCA: مبالغ غير متسقة ورقم ضريبي سيئ يُعلَّمان', () {
    final d = ZatcaQr.decode(
      ZatcaQr.encode(
        seller: 'x',
        vatNumber: '12345',
        timestamp: '2026-12-01T10:30:00Z',
        total: '100',
        vat: '60',
      ),
    )!;
    expect(d.vatNumberLooksValid, isFalse);
    expect(d.amountsConsistent, isFalse);
  });

  test('ZATCA: نصوص QR عشوائية أو تالفة تعيد null', () {
    for (final s in [
      '',
      'hello world',
      'https://example.com/pay?id=1',
      'AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA=',
    ]) {
      expect(ZatcaQr.decode(s), isNull, reason: s);
    }
  });

  test('تصنيف المستندات', () {
    expect(
      DocumentClassifier.classify(
        'فاتورة ضريبية الرقم الضريبي 3101 المجموع 115',
      ),
      DocKind.invoice,
    );
    expect(
      DocumentClassifier.classify('سند قبض استلمت من أحمد مبلغ 500'),
      DocKind.voucher,
    );
    expect(
      DocumentClassifier.classify('عقد إيجار الطرف الأول الطرف الثاني بنود'),
      DocKind.contract,
    );
    expect(
      DocumentClassifier.classify('بطاقة الهوية رقم الهوية تاريخ الميلاد'),
      DocKind.idCard,
    );
    expect(
      DocumentClassifier.classify('ملاحظات عشوائية بلا نوع واضح'),
      DocKind.other,
    );
    expect(DocKindX.fromApi('id'), DocKind.idCard);
    expect(DocKindX.fromApi('zzz'), DocKind.other);
    expect(DocKind.idCard.isSensitive, isTrue);
    expect(DocKind.invoice.isFinancial, isTrue);
  });
}
