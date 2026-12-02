/// خدمة الملاحظات الصوتية — قراءة وكتابة جدول voice_notes.
///
/// كل الكتابات عبر `DbHelper.guardWrite` (حماية تبديل المتجر)،
/// والقارئ يقبل حقن فتح قاعدة مختلفة للاختبارات (SQLite FFI
/// مؤقتة). الجدول يُنشأ بترحيل v20.
library;

import 'package:sqflite/sqflite.dart';

import '../database/db_helper.dart';
import '../voice/voice_note_engine.dart';

class VoiceNoteService {
  VoiceNoteService({Future<Database> Function()? openDb})
    : _openDb = openDb ?? (() => DbHelper.instance.database);

  /// مفردة التطبيق.
  static final VoiceNoteService instance = VoiceNoteService();

  final Future<Database> Function() _openDb;

  /// ملاحظات مرجع محدد — الأحدث أولاً ومحدودة بالحد المعلن.
  /// أي فشل قراءة يعود بقائمة فارغة ولا يُثار.
  Future<List<VoiceNoteRecord>> loadFor(
    VoiceNoteRefType refType,
    String refKey,
  ) async {
    try {
      final db = await _openDb();
      final key = refKey.trim();
      if (key.isEmpty) return const [];
      final rows = await db.query(
        'voice_notes',
        where: 'ref_type = ? AND ref_key = ?',
        whereArgs: [refType.storage, key],
        orderBy: 'created_at DESC, id DESC',
        limit: kVoiceNotesPerRefLimit,
      );
      return [
        for (final r in rows) VoiceNoteRecord.fromMap(Map.of(r)),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// إضافة ملاحظة (يبنيها المحرك بالتطبيع والقص) عبر guardWrite.
  /// يعيد السجل المحفوظ بمعرفه، أو null عند الفشل الصامت.
  Future<VoiceNoteRecord?> add(VoiceNoteRecord note) async {
    try {
      final db = await _openDb();
      return await DbHelper.instance.guardWrite(() async {
        final id = await db.insert('voice_notes', note.toMap());
        return VoiceNoteRecord(
          id: id,
          refType: note.refType,
          refKey: note.refKey,
          text: note.text,
          createdAtIso: note.createdAtIso,
        );
      });
    } catch (_) {
      return null;
    }
  }

  /// إضافة مباشرة من نص منقول صوتياً — الطريق المعتاد من الواجهة.
  Future<VoiceNoteRecord?> addText({
    required VoiceNoteRefType refType,
    required String refKey,
    required String text,
    DateTime? now,
  }) {
    final note = VoiceNoteEngine.create(
      refType: refType,
      refKey: refKey,
      text: text,
      now: now,
    );
    if (note.refKey.isEmpty || note.text.isEmpty) return Future.value(null);
    return add(note);
  }

  /// حذف ملاحظة بمعرفها — يعيد true عند النجاح.
  Future<bool> delete(int id) async {
    try {
      final db = await _openDb();
      return await DbHelper.instance.guardWrite(() async {
        final n = await db.delete(
          'voice_notes',
          where: 'id = ?',
          whereArgs: [id],
        );
        return n > 0;
      });
    } catch (_) {
      return false;
    }
  }
}
