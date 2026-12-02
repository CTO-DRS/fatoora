import 'package:flutter/material.dart';

import '../commerce/coupon_engine.dart';
import '../database/db_helper.dart';
import '../models/invoice.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../intelligence/installment_engine.dart';
import '../utils/formatters.dart';
import '../widgets/ui_kit.dart';
import 'package:provider/provider.dart';

/// شاشة إدارة برامج الولاء والكوبونات والتقسيط (البند 11).
///
/// ثلاثة أقسام: رصيد النقاط لكل عميل مع إضافة كسب/استرداد، الكوبونات
/// مع إضافة/حذف، وجدول دفعات فاتورة مع تعليم المدفوع. لا تُغيّر أي
/// شاشة قائمة — مسار مستقل يُفتح من مركز التقارير.
class LoyaltyScreen extends StatefulWidget {
  const LoyaltyScreen({super.key});

  @override
  State<LoyaltyScreen> createState() => _LoyaltyScreenState();
}

class _LoyaltyScreenState extends State<LoyaltyScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab = TabController(length: 3, vsync: this);
  List<Map<String, Object?>> _accounts = const [];
  List<Coupon> _coupons = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final accounts = await DbHelper.instance.getLoyaltyAccounts();
    final couponRows = await DbHelper.instance.getCoupons();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _coupons = [for (final r in couponRows) Coupon.fromMap(r)];
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الولاء والكوبونات والتقسيط'),
        bottom: TabBar(
          controller: _tab,
          tabs: const [
            Tab(icon: Icon(Icons.stars_rounded), text: 'النقاط'),
            Tab(icon: Icon(Icons.local_offer_rounded), text: 'الكوبونات'),
            Tab(icon: Icon(Icons.schedule_rounded), text: 'التقسيط'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tab,
              children: [
                _pointsTab(context),
                _couponsTab(context),
                const _InstallmentsTab(),
              ],
            ),
      floatingActionButton: _tab.index == 1
          ? FloatingActionButton.extended(
              onPressed: _addCoupon,
              icon: const Icon(Icons.add_rounded),
              label: const Text('كوبون جديد'),
              backgroundColor: const Color(0xFF12B886),
              foregroundColor: Colors.white,
            )
          : _tab.index == 0
          ? FloatingActionButton.extended(
              onPressed: _addPoints,
              icon: const Icon(Icons.add_rounded),
              label: const Text('إضافة نقاط'),
              backgroundColor: const Color(0xFF12B886),
              foregroundColor: Colors.white,
            )
          : null,
    );
  }

  // ---------- النقاط ----------
  Widget _pointsTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_accounts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.stars_outlined, size: 48, color: scheme.onSurfaceVariant),
              const SizedBox(height: 12),
              const Text('لا توجد حسابات ولاء بعد', style: TextStyle(fontSize: 14)),
              const SizedBox(height: 6),
              const Text(
                'أضف نقاطاً لعميل ليُنشأ حسابه تلقائياً.',
                style: TextStyle(fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
      itemCount: _accounts.length,
      itemBuilder: (context, i) {
        final a = _accounts[i];
        final name = '${a['customer_name'] ?? ''}';
        final points = (a['points'] as num?)?.toDouble() ?? 0;
        return SoftCard(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: const Color(0xFF12B886).withValues(alpha: 0.16),
              foregroundColor: const Color(0xFF0F766E),
              child: const Icon(Icons.person_rounded),
            ),
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(
              '$points نقطة · قيمة الاسترداد ${fmtMoney(points * 0.10)}',
              style: const TextStyle(fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_left_rounded),
          ),
        );
      },
    );
  }

  Future<void> _addPoints() async {
    final name = await _prompt('إضافة نقاط ولاء', 'اسم العميل');
    if (name == null || name.trim().isEmpty) return;
    final deltaStr = await _prompt('عدد النقاط', 'موجب = كسب، سالب = استرداد');
    if (deltaStr == null) return;
    final delta = double.tryParse(deltaStr);
    if (delta == null || delta == 0) return;
    final reason = await _prompt('السبب', 'سبب الحركة') ?? '';
    final messenger = ScaffoldMessenger.of(context);
    if (delta > 0) {
      // كسب موجب — مباشر عبر addLoyaltyPoints (داخل معاملة، يمنع السالب تلقائياً).
      try {
        await DbHelper.instance.addLoyaltyPoints(name, delta, reason);
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text('تعذر كسب النقاط: $e')));
      }
    } else {
      // استرداد سالب — يمرّ عبر LoyaltyEngine.redeem ويفرض الحد الأدنى
      // ومنع الرصيد السالب، ويعيّن قيمة الخصم للرسالة.
      try {
        final settings = context.read<SettingsProvider>();
        final policy = settings.loyaltyPolicy();
        final value = await DbHelper.instance.redeemLoyaltyPoints(
          name,
          -delta,
          policy: policy,
          reason: reason,
        );
        if (value == null) {
          messenger.showSnackBar(
            const SnackBar(content: Text('رصيد النقاط لا يكفي للاسترداد')),
          );
        } else {
          messenger.showSnackBar(
            SnackBar(content: Text('تم الاسترداد بقيمة خصم ${fmtMoney(value)}')),
          );
        }
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text('تعذر الاسترداد: $e')));
      }
    }
    await _reload();
  }

  // ---------- الكوبونات ----------
  Widget _couponsTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_coupons.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.local_offer_outlined, size: 48, color: scheme.onSurfaceVariant),
              const SizedBox(height: 12),
              const Text('لا توجد كوبونات بعد', style: TextStyle(fontSize: 14)),
              const SizedBox(height: 6),
              const Text(
                'اضغط «كوبون جديد» لإضافة كوبون خصم.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
      itemCount: _coupons.length,
      itemBuilder: (context, i) {
        final c = _coupons[i];
        final discount = c.discountAmount > 0
            ? '${fmtMoney(c.discountAmount)} مبلغ ثابت'
            : '${c.discountPercent.toStringAsFixed(0)}%';
        final valid = c.isValid();
        return SoftCard(
          child: ListTile(
            leading: Icon(
              valid ? Icons.local_offer_rounded : Icons.local_offer_outlined,
              color: valid ? const Color(0xFF12B886) : scheme.onSurfaceVariant,
            ),
            title: Text(c.code, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(
              'خصم $discount · استخدام ${c.usedCount}'
              '${c.maxUses > 0 ? '/${c.maxUses}' : ''}'
              '${c.validUntilIso.isNotEmpty ? ' · حتى ${fmtDate(c.validUntilIso)}' : ''}',
              style: const TextStyle(fontSize: 12),
            ),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => _deleteCoupon(c),
            ),
          ),
        );
      },
    );
  }

  Future<void> _addCoupon() async {
    final code = await _prompt('كوبون جديد', 'الكود (مثل SUMMER25)');
    if (code == null || code.trim().isEmpty) return;
    final pctStr = await _prompt('نسبة الخصم %', 'اتركها فارغة لاستخدام مبلغ ثابت');
    final amtStr = await _prompt('مبلغ الخصم الثابت', 'اتركه فارغاً لنسبة');
    final pct = double.tryParse(pctStr ?? '') ?? 0;
    final amt = double.tryParse(amtStr ?? '') ?? 0;
    final until = await _prompt('تاريخ الانتهاء (ISO)', 'مثل 2026-12-31T23:59:00.000');
    final coupon = Coupon(
      code: code.trim().toUpperCase(),
      discountPercent: pct,
      discountAmount: amt,
      validUntilIso: until ?? '',
      active: true,
    );
    await DbHelper.instance.saveCouponRow(coupon.toMap(nowIso: DateTime.now().toIso8601String()));
    await _reload();
  }

  Future<void> _deleteCoupon(Coupon c) async {
    if (c.id == null) return;
    await DbHelper.instance.deleteCoupon(c.id!);
    await _reload();
  }

  // ---------- مشترك ----------
  Future<String?> _prompt(String title, String hint) async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('موافق'),
          ),
        ],
      ),
    );
  }
}

/// قسم التقسيط: إدخال رقم فاتورة لعرض جدول دفعاتها وتعليم المدفوع.
class _InstallmentsTab extends StatefulWidget {
  const _InstallmentsTab();

  @override
  State<_InstallmentsTab> createState() => _InstallmentsTabState();
}

class _InstallmentsTabState extends State<_InstallmentsTab> {
  final _search = TextEditingController();
  List<Installment> _rows = const [];
  bool _searched = false;

  Future<void> _searchInvoice() async {
    final number = _search.text.trim();
    if (number.isEmpty) return;
    final docs = context.read<InvoicesProvider>().allInvoices;
    InvoiceDoc? found;
    for (final d in docs) {
      if (d.docNumber.trim() == number) {
        found = d;
        break;
      }
    }
    if (found == null || found.id == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لم أجد فاتورة بهذا الرقم')),
      );
      return;
    }
    final invId = found.id!;
    final rows = await DbHelper.instance.getInstallments(invId);
    if (!mounted) return;
    setState(() {
      _rows = [for (final r in rows) Installment.fromMap(r)];
      _searched = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  decoration: const InputDecoration(
                    labelText: 'رقم الفاتورة',
                    hintText: 'مثل FTR-0001',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  onSubmitted: (_) => _searchInvoice(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _searchInvoice,
                icon: const Icon(Icons.search_rounded),
                label: const Text('عرض'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF12B886),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
        if (_searched && _rows.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.schedule_send_rounded, size: 40, color: scheme.onSurfaceVariant),
                  const SizedBox(height: 10),
                  const Text('لا يوجد جدول تقسيط لهذه الفاتورة بعد'),
                ],
              ),
            ),
          )
        else if (_rows.isNotEmpty)
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: _rows.length,
              itemBuilder: (context, i) {
                final inst = _rows[i];
                return SoftCard(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: inst.paid
                          ? const Color(0xFF12B886).withValues(alpha: 0.16)
                          : (inst.isOverdue() ? Colors.red.withValues(alpha: 0.14) : scheme.surfaceContainerHighest),
                      child: Icon(
                        inst.paid ? Icons.check_rounded : Icons.schedule_rounded,
                        color: inst.paid ? const Color(0xFF0F766E) : (inst.isOverdue() ? Colors.red : scheme.onSurfaceVariant),
                      ),
                    ),
                    title: Text('الدفعة ${inst.sequence} — ${fmtMoney(inst.amount)}'),
                    subtitle: Text(
                      inst.dueDateIso == null
                          ? 'بلا تاريخ استحقاق'
                          : 'الاستحقاق: ${fmtDate(inst.dueDateIso!)}'
                      '${inst.paid ? " · مدفوعة ${fmtDate(inst.paidDateIso)}" : ""}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: inst.paid
                        ? null
                        : TextButton(
                            onPressed: () => _markPaid(inst),
                            child: const Text('تعليم كمدفوعة'),
                          ),
                  ),
                );
              },
            ),
          )
        else
          const Expanded(child: Center(child: Text('ابحث برقم فاتورة لعرض جدول تقسيطها'))),
      ],
    );
  }

  Future<void> _markPaid(Installment inst) async {
    if (inst.id == null) return;
    await DbHelper.instance.markInstallmentPaid(
      inst.id!,
      DateTime.now().toIso8601String(),
    );
    await _searchInvoice();
  }
}
