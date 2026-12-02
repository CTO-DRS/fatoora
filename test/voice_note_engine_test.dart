import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/voice/voice_note_engine.dart';

void main() {
  group('VoiceNoteEngine — بناء السجل والتطبيع', () {
    test('بناء سجل: تطبيع المفتاح والنص والوقت الممرر', () {
      final note = VoiceNoteEngine.create(
        refType: VoiceNoteRefType.customer,
        refKey: ' مؤسسة النخيل ',
        text: ' يتصل غداً  \nبعد العصر\tللمتابعة ',
        now: DateTime(2026, 12, 2, 9),
      );
      expect(note.refKey, 'مؤسسة النخيل');
      expect(note.text, contains('يتصل غداً'));
      expect(note.text, contains('بعد العصر'));
      expect(note.createdAtIso, '2026-12-02T09:00:00.000');
      expect(note.refType, VoiceNoteRefType.customer);
    });

    test('ضغط الفراغات المتتالية وإزالة ضوابط الاتجاه', () {
      final note = VoiceNoteEngine.create(
        refType: VoiceNoteRefType.customer,
        refKey: 'عميل',
        text: 'ملاحظة\u200f مع \u202Eتحويل\u0007   اتجاه ومسافات',
        now: DateTime(2026),
      );
      expect(note.text, 'ملاحظة مع تحويل اتجاه ومسافات');
    });

    test('قصّ النص الطويل إلى الحد المعلن', () {
      final note = VoiceNoteEngine.create(
        refType: VoiceNoteRefType.customer,
        refKey: 'عميل',
        text: 'ط' * 3000,
        now: DateTime(2026),
      );
      expect(note.text.length, kVoiceNoteTextMaxLength + '…[مقصوص]'.length);
      expect(note.text.endsWith('…[مقصوص]'), isTrue);
    });
  });

  group('VoiceNoteEngine — الترتيب والتصفية والحد', () {
    VoiceNoteRecord noteOf(String iso, int id, String key) => VoiceNoteRecord(
      id: id,
      refType: VoiceNoteRefType.customer,
      refKey: key,
      text: 'ملاحظة $id',
      createdAtIso: iso,
    );

    test('الأحدث أولاً والتعادل بالمعرف', () {
      final out = VoiceNoteEngine.sortAndCap([
        noteOf('2026-01-01T00:00:00.000', 1, 'عميل'),
        noteOf('2026-02-01T00:00:00.000', 3, 'عميل'),
        noteOf('2026-02-01T00:00:00.000', 2, 'عميل'),
      ]);
      expect(out.map((n) => n.id).toList(), [3, 2, 1]);
    });

    test('الحد الأقصى لكل مرجع يبقي الأحدث', () {
      final notes = [
        for (var i = 1; i <= 10; i++)
          noteOf(
            '2026-01-01T00:00:${i.toString().padLeft(2, '0')}.000',
            i,
            'عميل',
          ),
      ];
      final out = VoiceNoteEngine.sortAndCap(notes, limit: 3);
      expect(out.map((n) => n.id).toList(), [10, 9, 8]);
    });

    test('listFor يصفّي بالنوع والمفتاح المطبَّع', () {
      final notes = [
        noteOf('2026-01-01T00:00:00.000', 1, 'مؤسسة النخيل'),
        noteOf('2026-01-02T00:00:00.000', 2, 'مؤسسة النخيل'),
        VoiceNoteRecord(
          id: 3,
          refType: VoiceNoteRefType.invoice,
          refKey: 'مؤسسة النخيل',
          text: 'مستند',
          createdAtIso: '2026-01-03T00:00:00.000',
        ),
        noteOf('2026-01-04T00:00:00.000', 4, 'متجر آخر'),
      ];
      final out = VoiceNoteEngine.listFor(
        notes,
        refType: VoiceNoteRefType.customer,
        refKey: ' مؤسسة النخيل ',
      );
      expect(out.length, 2);
      expect(out.every((n) => n.id == 1 || n.id == 2), isTrue);
    });
  });

  group('VoiceNoteEngine — نص التقرير', () {
    test('الفارغ يعلن الصفر صراحةً بلا ادعاءات', () {
      final text = VoiceNoteEngine.buildReportText(
        const [],
        refType: VoiceNoteRefType.customer,
        refKey: 'عميل',
        now: DateTime(2026),
      );
      expect(text, contains('عدد الملاحظات: 0'));
      expect(text, contains('لا ملاحظات محفوظة'));
    });

    test('التقرير مرقم بزمن كل ملاحظة ونصها — حتمي', () {
      final notes = [
        VoiceNoteRecord(
          id: 1,
          refType: VoiceNoteRefType.customer,
          refKey: 'عميل',
          text: 'يطلب خصماً على الجملة',
          createdAtIso: '2026-12-01T10:00:00.000',
        ),
        VoiceNoteRecord(
          id: 2,
          refType: VoiceNoteRefType.customer,
          refKey: 'عميل',
          text: 'يتصل غداً بعد العصر',
          createdAtIso: '2026-12-02T09:00:00.000',
        ),
      ];
      final a = VoiceNoteEngine.buildReportText(
        notes,
        refType: VoiceNoteRefType.customer,
        refKey: 'عميل',
        now: DateTime(2026),
      );
      final b = VoiceNoteEngine.buildReportText(
        notes,
        refType: VoiceNoteRefType.customer,
        refKey: 'عميل',
        now: DateTime(2026),
      );
      expect(a, b);
      expect(a, contains('(1) 2026-12-02T09:00:00.000'));
      expect(a, contains('يتصل غداً بعد العصر'));
      expect(a, contains('يطلب خصماً على الجملة'));
    });
  });

  group('VoiceNoteRecord — التسلسل المتسامح', () {
    test('دورة toMap/fromMap تحفظ كل الحقول', () {
      final note = VoiceNoteEngine.create(
        refType: VoiceNoteRefType.invoice,
        refKey: 'FTR-0001',
        text: 'دفعة نقدية عند التسليم',
        now: DateTime(2026, 6, 1),
      );
      final map = note.toMap();
      final back = VoiceNoteRecord.fromMap(map);
      expect(back.refType, VoiceNoteRefType.invoice);
      expect(back.refKey, 'FTR-0001');
      expect(back.text, 'دفعة نقدية عند التسليم');
      expect(back.createdAtIso, note.createdAtIso);
    });

    test('قراءة متسامحة: صف قديم بلا حقول لا يُكسر', () {
      final back = VoiceNoteRecord.fromMap({});
      expect(back.refType, VoiceNoteRefType.customer);
      expect(back.text, '');
      expect(back.id, isNull);
    });
  });
}
