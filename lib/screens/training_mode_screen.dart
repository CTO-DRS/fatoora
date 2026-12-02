/// شاشة وضع التدريب (البند 13 — إضافات).
///
/// توضح الفكرة وتنفذ الدخول: إنشاء/تهيئة المتجر التدريبي المعزول
/// (قاعدة بيانات مستقلة تماماً) وبذر البيانات التجريبية الحتمية،
/// ثم إعادة تحميل المزودين. والخروج يعيد لأول متجر حقيقي.
/// ألوان النعناعي #12B886 والتيل #0F766E فقط، بلا ذهبي، ولا أي
/// كتابة تلمس متاجر المستخدم الحقيقية.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../commerce/demo_data_builder.dart';
import '../services/inventory_provider.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../services/store_profile_service.dart';
import '../services/training_mode_service.dart';

/// شاشة وضع التدريب.
class TrainingModeScreen extends StatefulWidget {
  const TrainingModeScreen({super.key});

  @override
  State<TrainingModeScreen> createState() => _TrainingModeScreenState();
}

class _TrainingModeScreenState extends State<TrainingModeScreen> {
  static const Color mint = Color(0xFF12B886);
  static const Color teal = Color(0xFF0F766E);

  bool _busy = false;
  TrainingSeedResult? _lastResult;

  /// الدخول: تبديل للمتجر التدريبي + بذر البيانات + إعادة تحميل
  /// المزودين (نفس نمط مبدّل المتاجر).
  Future<void> _enter() async {
    setState(() => _busy = true);
    try {
      final result = await enterTrainingMode();
      if (!mounted) return;
      await _reloadProviders();
      setState(() => _lastResult = result);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('أنت الآن في وضع التدريب — ${result.summaryText}'),
          backgroundColor: teal,
        ),
      );
    } on StoreSwitchBusyException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'توجد عملية كتابة جارية — أغلق أي فاتورة مفتوحة ثم أعد المحاولة',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر الدخول لوضع التدريب — حاول مجدداً'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// الخروج: التبديل لأول متجر حقيقي وإعادة تحميل المزودين.
  Future<void> _exit() async {
    setState(() => _busy = true);
    try {
      final target = await exitTrainingMode();
      if (!mounted) return;
      await _reloadProviders();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            target == null
                ? 'لا يوجد متجر حقيقي للعودة إليه'
                : 'خرجت من وضع التدريب — عدت إلى متجرك الحقيقي',
          ),
          backgroundColor: mint,
        ),
      );
      if (target != null && mounted) Navigator.of(context).pop();
    } on StoreSwitchBusyException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('توجد عملية كتابة جارية — أعد المحاولة بعد لحظات'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر الخروج — حاول مجدداً')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reloadProviders() async {
    await context.read<InvoicesProvider>().load();
    await context.read<InventoryProvider>().load();
    await context.read<SettingsProvider>().load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inTraining = isTrainingStoreActive();
    return Scaffold(
      appBar: AppBar(title: const Text('وضع التدريب')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.school_rounded, size: 56, color: mint),
            const SizedBox(height: 12),
            Text(
              'جرّب كل ميزات فاتورة ببيانات تجريبية بلا خوف',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            Card(
              elevation: 0,
              color: mint.withValues(alpha: 0.08),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    _FeatureLine(
                      icon: Icons.inventory_2_rounded,
                      text: '8 أصناف نموذجية بالتصنيفات والباركود والأسعار',
                    ),
                    _FeatureLine(
                      icon: Icons.people_alt_rounded,
                      text: '5 عملاء: آجلون بنَسب سماح ونقديون',
                    ),
                    _FeatureLine(
                      icon: Icons.receipt_long_rounded,
                      text:
                          '6 مستندات: فواتير مدفوعة وجزئية وآجلة، عرض سعر، '
                          'وإشعار دائن — بأرقام تبدأ بـ T-',
                    ),
                    _FeatureLine(
                      icon: Icons.lock_outline_rounded,
                      text:
                          'عزل كامل: متجر تدريبي بقاعدة بيانات مستقلة — '
                          'بياناتك الحقيقية لا تُلمس إطلاقاً',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (inTraining) ...[
              Card(
                elevation: 0,
                color: teal.withValues(alpha: 0.10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: teal, width: 1),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(Icons.play_circle_rounded, color: teal),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'وضع التدريب مفعّل الآن — المتجر النشط '
                          '«${DemoDataBuilder.trainingStoreName}». كل ما '
                          'تضيفه هنا تجريبي ويبقى معزولاً حتى تحذف المتجر.',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_lastResult != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _lastResult!.summaryText,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: teal),
                onPressed: _busy ? null : _exit,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.logout_rounded),
                label: const Text('الخروج والعودة لمتجري الحقيقي'),
              ),
            ] else ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: mint),
                onPressed: _busy ? null : _enter,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.play_arrow_rounded),
                label: const Text('دخول وضع التدريب'),
              ),
              const SizedBox(height: 10),
              Center(
                child: Text(
                  'الخروج متاح في أي لحظة من هذه الشاشة نفسها',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// سطر ميزة داخل بطاقة الشرح.
class _FeatureLine extends StatelessWidget {
  const _FeatureLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: const Color(0xFF0F766E)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }
}
