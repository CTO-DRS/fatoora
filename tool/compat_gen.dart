// مولد عينة توافق: يشفّر بنفس مسار التطبيق ويطبع JSON للتحقق بـ Node WebCrypto.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fatoora/sharing/share_link_crypto.dart';

Future<void> main() async {
  final plain = utf8.encode('%PDF-compat-fatoora-فاتورة-مشتركة');
  final enc = await ShareLinkCrypto.encrypt(Uint8List.fromList(plain));
  stdout.write(jsonEncode({
    'plain': base64.encode(plain),
    'blob': base64.encode(enc.blob),
    'key': enc.keyB64u,
  }));
}
