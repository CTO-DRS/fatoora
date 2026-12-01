import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// صفحة مسح باركود/QR بالكاميرا: تُرجع أول نص مقروء ثم تُغلق.
class BarcodeScanPage extends StatefulWidget {
  const BarcodeScanPage({super.key});

  @override
  State<BarcodeScanPage> createState() => _BarcodeScanPageState();
}

class _BarcodeScanPageState extends State<BarcodeScanPage> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مسح باركود')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_done) return;
          for (final b in capture.barcodes) {
            final v = b.rawValue;
            if (v != null && v.trim().isNotEmpty) {
              _done = true;
              Navigator.of(context).pop(v);
              return;
            }
          }
        },
        errorBuilder: (context, error, child) => const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('تعذر تشغيل الكاميرا — تحقق من إذن الكاميرا'),
          ),
        ),
      ),
    );
  }
}
