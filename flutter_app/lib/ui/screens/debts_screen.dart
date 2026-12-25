import 'package:flutter/material.dart';
import '../widgets/compact_snack.dart';
import 'package:provider/provider.dart';

import '../../data/app_state.dart';
import '../../domain/arabic_search.dart';
import '../../domain/pricing.dart';
import '../../domain/sales_logic.dart';
import '../../models/models.dart';
import '../widgets/confirm_dialog.dart';

class DebtsScreen extends StatefulWidget {
  const DebtsScreen({super.key});

  @override
  State<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends State<DebtsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    showCompactSnackBar(context, msg, isError: isError);
  }

  Future<void> _openAddCustomerDialog(AppState state) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة زبون جديد'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'اسم الزبون *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'رقم الهاتف (اختياري)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'ملاحظة (اختياري)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                await state.addQuickCustomer(
                  name: nameCtrl.text,
                  phone: phoneCtrl.text,
                  note: noteCtrl.text,
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                _showSnack('تمت إضافة الزبون بنجاح');
              } on ArgumentError catch (e) {
                _showSnack(e.message.toString(), isError: true);
              }
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      noteCtrl.dispose();
    });
  }

  Future<void> _openAddDebtEntryDialog(
    BuildContext context,
    AppState state, {
    required Customer customer,
    required String type,
  }) async {
    final isPayment = type == 'payment';
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isPayment ? 'تسجيل دفعة سداد — ${customer.name}' : 'تسجيل دين — ${customer.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: amountCtrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'المبلغ (ل.س) *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: noteCtrl,
              decoration: InputDecoration(
                labelText: isPayment ? 'ملاحظة (مثال: دفعة نقدية)' : 'ملاحظة (مثال: أغراض منزلية)',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final parsed = parseNumber(amountCtrl.text)?.round();
              if (parsed == null || parsed <= 0) {
                _showSnack('أدخل مبلغاً أكبر من صفر', isError: true);
                return;
              }
              try {
                await state.addDebtEntry(
                  customerId: customer.id,
                  type: type,
                  amountSyp: parsed,
                  note: noteCtrl.text,
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                _showSnack(isPayment ? 'تم تسجيل دفعة السداد ✓' : 'تم تسجيل الدين ✓');
              } on ArgumentError catch (e) {
                _showSnack(e.message.toString(), isError: true);
              }
            },
            child: Text(isPayment ? 'تسجيل السداد' : 'تسجيل الدين'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      amountCtrl.dispose();
      noteCtrl.dispose();
    });
  }

  Future<void> _openCustomerDetailSheet(BuildContext context, String customerId) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) {
        return Consumer<AppState>(
          builder: (ctx, state, _) {
            Customer? customer;
            for (final c in state.customers) {
              if (c.id == customerId) {
                customer = c;
                break;
              }
            }
            if (customer == null) {
              return const SizedBox.shrink();
            }
            final activeCustomer = customer;
            final entries = state.debtEntries
                .where((e) => e.customerId == activeCustomer.id)
                .toList();
            final balance = calculateCustomerBalance(entries, activeCustomer.id);

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.78,
              minChildSize: 0.5,
              maxChildSize: 0.95,
              builder: (_, scrollController) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  activeCustomer.name,
                                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                                ),
                                if (activeCustomer.phone.isNotEmpty)
                                  Text(activeCustomer.phone, style: Theme.of(ctx).textTheme.bodySmall),
                                if (activeCustomer.note.isNotEmpty)
                                  Text(activeCustomer.note, style: Theme.of(ctx).textTheme.bodySmall),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'حذف الزبون',
                            onPressed: () async {
                              final ok = await showArabicConfirmDialog(
                                ctx,
                                title: 'حذف الزبون',
                                message: 'سيتم حذف «${activeCustomer.name}» وجميع قيود ديونه نهائياً.',
                                confirmLabel: 'حذف',
                                isDestructive: true,
                              );
                              if (ok) {
                                await state.deleteCustomer(activeCustomer.id);
                                if (ctx.mounted) Navigator.of(ctx).pop();
                                _showSnack('تم حذف الزبون');
                              }
                            },
                            icon: Icon(Icons.delete_outline, color: Colors.red.shade600),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              const Text('الرصيد المتبقي:', style: TextStyle(fontWeight: FontWeight.bold)),
                              const Spacer(),
                              Text(
                                balance > 0 ? formatSyp(balance) : 'خالص (0 ل.س)',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: balance > 0
                                      ? Colors.red.shade600
                                      : Theme.of(ctx).colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(foregroundColor: Colors.orange.shade800),
                              onPressed: () => _openAddDebtEntryDialog(
                                ctx,
                                state,
                                customer: activeCustomer,
                                type: 'debt',
                              ),
                              icon: const Icon(Icons.add_circle_outline, size: 18),
                              label: const Text('تسجيل دين'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => _openAddDebtEntryDialog(
                                ctx,
                                state,
                                customer: activeCustomer,
                                type: 'payment',
                              ),
                              icon: const Icon(Icons.payments_outlined, size: 18),
                              label: const Text('تسجيل سداد'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'سجل الحركات (${entries.length})',
                        style: Theme.of(ctx).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Expanded(
                        child: entries.isEmpty
                            ? const Center(child: Text('لا توجد حركات مسجلة لهذا الزبون بعد.'))
                            : ListView.builder(
                                controller: scrollController,
                                itemCount: entries.length,
                                itemBuilder: (_, idx) {
                                  final entry = entries[idx];
                                  final isPay = entry.type == 'payment';
                                  final dateStr = entry.createdAt.length >= 16
                                      ? entry.createdAt.substring(0, 16).replaceFirst('T', ' ')
                                      : entry.createdAt;
                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 6),
                                    child: ListTile(
                                      leading: Icon(
                                        isPay ? Icons.arrow_downward : Icons.arrow_upward,
                                        color: isPay ? Colors.green.shade600 : Colors.red.shade600,
                                      ),
                                      title: Text(
                                        '${isPay ? 'سداد' : 'دين'}: ${formatSyp(entry.amountSyp)}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: isPay ? Colors.green.shade700 : Colors.red.shade700,
                                        ),
                                      ),
                                      subtitle: Text(
                                        [
                                          if (entry.note.isNotEmpty) entry.note,
                                          dateStr,
                                          if (entry.workerName.isNotEmpty) 'الموظف: ${entry.workerName}',
                                        ].join(' • '),
                                      ),
                                      trailing: IconButton(
                                        tooltip: 'حذف القيد',
                                        onPressed: () async {
                                          final ok = await showArabicConfirmDialog(
                                            ctx,
                                            title: 'حذف القيد',
                                            message: 'هل تريد حذف هذا القيد من حساب الزبون؟',
                                            confirmLabel: 'حذف',
                                            isDestructive: true,
                                          );
                                          if (ok) {
                                            await state.deleteDebtEntry(entry.id);
                                          }
                                        },
                                        icon: Icon(Icons.delete_outline, size: 19, color: Colors.red.shade600),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final balances = <String, int>{};
    var totalReceivables = 0;
    var debtorsCount = 0;

    for (final c in state.customers) {
      final bal = calculateCustomerBalance(state.debtEntries, c.id);
      balances[c.id] = bal;
      if (bal > 0) {
        totalReceivables += bal;
        debtorsCount += 1;
      }
    }

    final normQ = normalizeArabicBase(_query);
    final filtered = state.customers.where((c) {
      if (normQ.isEmpty) return true;
      return normalizeArabicBase(c.name).contains(normQ) ||
          normalizeDigits(c.phone).contains(normalizeDigits(_query));
    }).toList()
      ..sort((a, b) {
        final cmp = (balances[b.id] ?? 0).compareTo(balances[a.id] ?? 0);
        if (cmp != 0) return cmp;
        return a.name.compareTo(b.name);
      });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  Chip(
                    avatar: const Icon(Icons.account_balance_wallet_outlined, size: 18),
                    label: Text('إجمالي الديون: ${formatSyp(totalReceivables)}'),
                  ),
                  Chip(label: Text('المدينون: $debtorsCount من ${state.customers.length}')),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'ابحث باسم الزبون أو هاتفه...',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => _openAddCustomerDialog(state),
                icon: const Icon(Icons.person_add_alt_1, size: 18),
                label: const Text('زبون'),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      state.customers.isEmpty
                          ? 'لا يوجد زبائن في دفتر الديون بعد — اضغط «زبون» للإضافة'
                          : 'لا توجد نتائج مطابقة للبحث',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                  itemCount: filtered.length,
                  itemBuilder: (ctx, idx) {
                    final customer = filtered[idx];
                    final bal = balances[customer.id] ?? 0;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          child: Text(customer.name.isNotEmpty ? customer.name.characters.first : '؟'),
                        ),
                        title: Text(customer.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: customer.phone.isNotEmpty ? Text(customer.phone) : null,
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              bal > 0 ? formatSyp(bal) : 'خالص',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: bal > 0
                                    ? Colors.red.shade600
                                    : Theme.of(context).colorScheme.primary,
                              ),
                            ),
                            const Text('التفاصيل ◂', style: TextStyle(fontSize: 11)),
                          ],
                        ),
                        onTap: () => _openCustomerDetailSheet(context, customer.id),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
