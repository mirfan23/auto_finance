import 'package:auto_finance/core/providers/money_visibility_provider.dart';
import 'package:auto_finance/features/inbox/application/financial_insight_store.dart';
import 'package:auto_finance/features/inbox/application/financial_insights_provider.dart';
import 'package:auto_finance/features/inbox/domain/financial_insight.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class FinancialInsightsList extends ConsumerWidget {
  const FinancialInsightsList({super.key, this.history = false});

  final bool history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(financialInsightsProvider);
    return feed.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Center(
        child: TextButton(
          onPressed: () => ref.invalidate(financialInsightsProvider),
          child: const Text('Informasi belum bisa dimuat. Coba lagi'),
        ),
      ),
      data: (data) {
        final rows = history ? data.history : data.active;
        if (rows.isEmpty) {
          return history
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Belum ada riwayat insight.'),
                )
              : const Center(child: Text('Belum ada informasi baru.'));
        }
        final cards = [
          for (final row in rows) _InsightCard(entry: row, history: history),
        ];
        return history
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: cards,
              )
            : ListView(padding: const EdgeInsets.all(16), children: cards);
      },
    );
  }
}

class _InsightCard extends ConsumerWidget {
  const _InsightCard({required this.entry, required this.history});

  final InsightEntry entry;
  final bool history;

  Future<void> _mark(
    BuildContext context,
    WidgetRef ref, {
    required bool dismiss,
  }) async {
    final item = entry.insight;
    try {
      await ref
          .read(financialInsightStoreProvider)
          .mark(item.id, DateTime.now(), dismiss: dismiss);
      if (!context.mounted) return;
      ref.invalidate(financialInsightsProvider);
      if (!dismiss) {
        final route = switch (item.kind) {
          InsightKind.bills => '/analytics/recurring',
          InsightKind.unusualTransaction =>
            '/transaction/${Uri.encodeComponent(item.transactionId!)}',
          _ => '/analytics/cycle',
        };
        context.push(route);
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Status insight belum bisa disimpan.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = entry.insight;
    final hidden = ref.watch(hideMoneyValuesProvider);
    String money(int amount) =>
        hidden ? '••••••' : FormatterHelper.formatRupiah(amount);
    final title = switch (item.kind) {
      InsightKind.overBudget => 'Batas siklus terlampaui',
      InsightKind.nearBudget => 'Pengeluaran mendekati batas',
      InsightKind.bills => 'Tagihan minggu ini',
      InsightKind.smallSpending => 'Belanja kecil menumpuk',
      InsightKind.spendingSpike => 'Pengeluaran siklus melonjak',
      InsightKind.unusualTransaction => 'Pengeluaran tidak biasa',
    };
    final reason = switch (item.kind) {
      InsightKind.overBudget || InsightKind.nearBudget =>
        '${money(item.amount)} terpakai dari batas ${money(item.reference)}.',
      InsightKind.bills =>
        '${item.reference} tagihan terjadwal. Perkiraan total ${money(item.amount)}.',
      InsightKind.smallSpending =>
        '${item.reference} pengeluaran di bawah Rp30.000 per transaksi, total ${money(item.amount)} dalam siklus ini.',
      InsightKind.spendingSpike =>
        '${money(item.amount)} dibanding ${money(item.reference)} pada bagian awal yang setara di siklus sebelumnya.',
      InsightKind.unusualTransaction =>
        '${money(item.amount)} dibanding median ${money(item.reference)} untuk kategori yang sama dalam 90 hari terakhir.',
    };
    final inactive = entry.inactiveAt;
    final historyDate = entry.dismissedAt ?? inactive;
    final status = entry.dismissedAt != null
        ? 'Ditutup'
        : inactive != null && !inactive.isBefore(item.expiresAt)
        ? 'Kedaluwarsa'
        : 'Tidak lagi aktif';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          switch (item.kind) {
            InsightKind.overBudget ||
            InsightKind.nearBudget => Icons.pie_chart_outline,
            InsightKind.bills => Icons.event_outlined,
            InsightKind.smallSpending => Icons.shopping_bag_outlined,
            InsightKind.spendingSpike => Icons.trending_up,
            InsightKind.unusualTransaction => Icons.warning_amber_rounded,
          },
          color: switch (item.kind) {
            InsightKind.overBudget => Theme.of(context).colorScheme.error,
            InsightKind.nearBudget => Colors.orange.shade900,
            InsightKind.bills => Colors.indigo.shade600,
            InsightKind.smallSpending => Colors.teal.shade700,
            InsightKind.spendingSpike => Colors.deepPurple.shade600,
            InsightKind.unusualTransaction => Colors.pink.shade700,
          },
        ),
        title: Text(
          title,
          style: !history && entry.readAt == null
              ? const TextStyle(fontWeight: FontWeight.w700)
              : null,
        ),
        subtitle: Text(
          history && historyDate != null
              ? '$status · ${DateFormat('d MMM yyyy', 'id').format(historyDate)}\n$reason'
              : reason,
        ),
        onTap: history ? null : () => _mark(context, ref, dismiss: false),
        trailing: history
            ? null
            : IconButton(
                tooltip: 'Tutup informasi',
                icon: const Icon(Icons.close),
                onPressed: () => _mark(context, ref, dismiss: true),
              ),
      ),
    );
  }
}
