import 'package:flutter/material.dart';

import '../utils/platform_detector.dart';

/// شاشة قفل التطبيق، مع خيار PIN مباشر على Windows دون تشغيل Windows Hello.
class AppLockScreen extends StatelessWidget {
  const AppLockScreen({
    required this.onUnlock,
    required this.onPinUnlock,
    super.key,
  });

  /// الفتح بالقياسات الحيوية إن توفرت، ثم PIN عند الحاجة.
  final VoidCallback onUnlock;

  /// التحقق مباشرةً من PIN التطبيق.
  final VoidCallback onPinUnlock;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Container(
        width: double.infinity,
        color: scheme.surface,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_rounded, size: 64, color: scheme.primary),
            const SizedBox(height: 16),
            Text(
              'التطبيق مقفل',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'البيانات المالية محمية — افتح القفل للمتابعة',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onUnlock,
              icon: const Icon(Icons.fingerprint),
              label: const Text('فتح القفل'),
            ),
            if (PlatformDetector.isWindows) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onPinUnlock,
                icon: const Icon(Icons.dialpad_rounded),
                label: const Text('إدخال رمز القفل'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
