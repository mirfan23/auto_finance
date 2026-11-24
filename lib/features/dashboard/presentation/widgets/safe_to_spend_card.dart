import 'package:auto_finance/core/providers/money_visibility_provider.dart';
import 'package:auto_finance/features/dashboard/application/providers/safe_to_spend_provider.dart';
import 'package:auto_finance/features/dashboard/domain/safe_to_spend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class SafeToSpendCard extends ConsumerWidget {
  static const title = 'Estimasi belanja tambahan sampai gajian';
  const SafeToSpendCard({super.key, this.inConversation = false});

  final bool inConversation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final forecast = ref.watch(safeToSpendProvider);
    final hidden = ref.watch(hideMoneyValuesProvider);
    return Padding(
      padding: inConversation
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Card(
        child: forecast.when(
          loading: () => const ListTile(
            leading: Icon(Icons.shield_outlined),
            title: Text(SafeToSpendCard.title),
            subtitle: Text('Menghitung estimasi sampai gajian.'),
          ),
          error: (_, _) => ListTile(
            leading: const Icon(Icons.shield_outlined),
            title: const Text(SafeToSpendCard.title),
            subtitle: const Text('Data estimasi belum bisa dimuat.'),
            trailing: IconButton(
              tooltip: 'Coba lagi',
              onPressed: () => ref.invalidate(safeToSpendProvider),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
          data: (value) => _EstimateDetails(value: value, hidden: hidden),
        ),
      ),
    );
  }
}

class _EstimateDetails extends StatelessWidget {
  const _EstimateDetails({required this.value, required this.hidden});

  final SafeToSpend value;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = DateFormat('d MMM yyyy', 'id').format(value.payday);
    final amount = value.safeAmount;
    String money(int amount) => FormatterHelper.formatRupiah(amount);
    final explanation = switch (value.gap) {
      ForecastGap.noActiveWallet =>
        'Tambahkan dompet aktif untuk menghitung estimasi.',
      ForecastGap.insufficientHistory =>
        'Estimasi perlu minimal 14 hari riwayat dan pengeluaran di 7 hari berbeda.',
      ForecastGap.invalidBillEstimate =>
        'Periksa nominal tagihan sebelum gajian.',
      null when amount == 0 && value.forecastBalance < 0 =>
        hidden
            ? 'Saldo diperkirakan kurang untuk menutup cadangan sampai gajian.'
            : 'Saldo diperkirakan kurang ${money(-value.forecastBalance)} untuk menutup cadangan sampai gajian.',
      null when amount == 0 && value.cycleBudgetRemaining != null =>
        'Batas pengeluaran siklus tidak menyisakan ruang belanja tambahan.',
      null when amount == 0 =>
        'Cadangan sampai gajian memakai seluruh saldo tercatat.',
      null => 'Perkiraan ruang belanja di luar cadangan yang sudah dihitung.',
    };
    return ExpansionTile(
      leading: Icon(Icons.shield_outlined, color: theme.colorScheme.primary),
      title: const Text(SafeToSpendCard.title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (amount != null)
            Text(
              hidden ? 'Nominal disembunyikan' : money(amount),
              style: theme.textTheme.titleLarge,
            ),
          Text('Gajian $date · ${value.daysLeft} hari lagi'),
          Text(explanation),
          if (!value.hasConfirmedBills)
            const Text('Belum ada tagihan berulang yang dikonfirmasi.'),
        ],
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (value.walletNames.isNotEmpty)
          Text('Dompet aktif yang dihitung · ${value.walletNames.join(', ')}'),
        const Text(
          'Saldo tercatat dikurangi cadangan tagihan dan pengeluaran harian.',
        ),
        if (!hidden) ...[
          _line('Saldo dompet aktif tercatat', money(value.recordedBalance)),
          _line('Cadangan tagihan hingga gajian', money(value.billReserve)),
          if (amount != null) ...[
            _line(
              'Rata-rata harian · ${value.historyDays} hari',
              money(value.dailySpending),
            ),
            _line('Cadangan pengeluaran harian', money(value.spendingReserve)),
            if (value.cycleBudgetRemaining case final remaining?)
              _line(
                'Sisa batas pengeluaran siklus',
                money(remaining < 0 ? 0 : remaining),
              ),
            const Divider(),
            if (value.forecastBalance < 0)
              _line('Perkiraan kekurangan saldo', money(-value.forecastBalance))
            else
              _line(
                'Proyeksi saldo sebelum gajian',
                money(value.forecastBalance),
              ),
          ],
        ],
        const SizedBox(height: 8),
        const Text(
          'Perkiraan memakai saldo tercatat dan tagihan yang sudah dikonfirmasi. '
          'Pemasukan mendatang dan tagihan yang belum dicatat belum masuk hitungan.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => context.push('/analytics/recurring'),
            child: const Text('Lihat tagihan berulang'),
          ),
        ),
      ],
    );
  }

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Text(value),
      ],
    ),
  );
}
