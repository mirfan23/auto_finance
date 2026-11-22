import 'package:auto_finance/features/analytics/domain/cycle_transfer_candidate.dart';
import 'package:auto_finance/core/helpers/bank_helper.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:auto_finance/core/helpers/category_helper.dart';
import 'package:go_router/go_router.dart';
import 'package:auto_finance/features/analytics/application/payday_settings_provider.dart';
import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/presentation/widgets/transaction_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:intl/intl.dart';

final _selectedPaydayMonth = StateProvider.autoDispose<DateTime?>(
  (ref) => null,
);

PaydayPeriod _selectedPeriod(
  PaydaySettings settings,
  DateTime? month,
  DateTime now,
) => month == null
    ? settings.currentPeriod(now)
    : settings.periodForMonth(month);

class PaydayCycleTab extends ConsumerStatefulWidget {
  const PaydayCycleTab({super.key, required this.transactions});

  final List<Transaction> transactions;

  @override
  ConsumerState<PaydayCycleTab> createState() => _PaydayCycleTabState();
}

class _PaydayCycleTabState extends ConsumerState<PaydayCycleTab> {
  String _money(int value) => FormatterHelper.formatRupiah(value);

  @override
  Widget build(BuildContext context) {
    return ref
        .watch(paydaySettingsProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(paydaySettingsProvider),
              child: const Text('Siklus belum bisa dimuat. Coba lagi'),
            ),
          ),
          data: (settings) =>
              _content(settings),
        );
  }

  Widget _content(PaydaySettings settings) {
    final today = DateTime.now();
    final period = _selectedPeriod(
      settings,
      ref.watch(_selectedPaydayMonth),
      today,
    );
    final projection = projectCycleTransfers(
      widget.transactions,
      settings,
      period: period,
    );
    final rows = projection.rows;
    final groups = {
      for (final flow in CycleCashFlow.values)
        flow: rows
            .where((row) => projection.settings.flowFor(row) == flow)
            .toList(),
    };
    int total(CycleCashFlow flow) =>
        groups[flow]!.fold(0, (sum, row) => sum + row.amount);
    final income = total(CycleCashFlow.income);
    final expenses = total(CycleCashFlow.expense);
    const smallPurchaseLimit = 30000;
    final smallPurchases = groups[CycleCashFlow.expense]!
        .where((row) => row.amount > 0 && row.amount < smallPurchaseLimit)
        .toList();
    final smallTotal = smallPurchases.fold(0, (sum, row) => sum + row.amount);
    final limit = settings.limit;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final alert = cycleLimitStatus(expenses, limit);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Table(
                  columnWidths: const {
                    0: FlexColumnWidth(),
                    1: FlexColumnWidth(),
                  },
                  border: TableBorder(
                    verticalInside: BorderSide(color: colors.outlineVariant),
                  ),
                  children: [
                    TableRow(
                      children: [
                        _comparisonCell(
                          'Pemasukan nyata',
                          income,
                          groups[CycleCashFlow.income]!.length,
                        ),
                        _comparisonCell(
                          'Pengeluaran nyata',
                          expenses,
                          groups[CycleCashFlow.expense]!.length,
                        ),
                      ],
                    ),
                  ],
                ),
                const Divider(),
                _amountRow('Arus kas bersih', income - expenses),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Batas pengeluaran per siklus',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          _editPaydaySettings(context, ref, settings),
                      child: Text(limit > 0 ? 'Ubah' : 'Atur'),
                    ),
                  ],
                ),
                if (limit > 0) ...[
                  LinearProgressIndicator(
                    value: (expenses / limit).clamp(0, 1),
                    color: alert == CycleLimitStatus.exceeded
                        ? colors.error
                        : null,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${(expenses * 100 / limit).floor()}% terpakai · ${_money(expenses)} dari ${_money(limit)}',
                  ),
                  Text(
                    expenses > limit
                        ? 'Melebihi batas ${_money(expenses - limit)}'
                        : expenses == limit
                        ? 'Batas pengeluaran tercapai'
                        : 'Sisa batas ${_money(limit - expenses)}',
                    style: TextStyle(
                      color: alert == CycleLimitStatus.exceeded
                          ? colors.error
                          : null,
                    ),
                  ),
                ] else
                  const Text('Batas belum diatur.'),
              ],
            ),
          ),
        ),
        Card(
          margin: const EdgeInsets.only(top: 8),
          child: ListTile(
            title: const Text('Belanja kecil yang menumpuk'),
            isThreeLine: smallPurchases.isNotEmpty,
            subtitle: Text(
              smallPurchases.isEmpty
                  ? 'Belum ada pengeluaran di bawah ${_money(smallPurchaseLimit)}'
                  : '${_money(smallTotal)} · ${smallPurchases.length} transaksi\n'
                        'Di bawah ${_money(smallPurchaseLimit)} per transaksi',
            ),
            trailing: smallPurchases.isEmpty
                ? null
                : const Icon(Icons.chevron_right_rounded),
            leading: smallPurchases.isEmpty
                ? null
                : const Icon(Icons.receipt_long_outlined),
            onTap: smallPurchases.isEmpty
                ? null
                : () => _showSmallPurchases(
                    smallPurchases,
                    smallTotal,
                    smallPurchaseLimit,
                  ),
          ),
        ),
        if (groups[CycleCashFlow.income]!.isNotEmpty ||
            groups[CycleCashFlow.expense]!.isNotEmpty ||
            groups[CycleCashFlow.internal]!.isNotEmpty)
          Card(
            margin: const EdgeInsets.only(top: 8),
            child: ExpansionTile(
              key: PageStorageKey((period.start, 'comparison')),
              title: const Text('Rincian pemasukan, pengeluaran, dan transfer'),
              childrenPadding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                _transactionTable(
                  groups[CycleCashFlow.income]!,
                  groups[CycleCashFlow.expense]!,
                  combineCycleTransfers(
                    groups[CycleCashFlow.internal]!,
                    projection.settings,
                  ),
                  settings,
                ),
              ],
            ),
          ),
        for (final flow in [CycleCashFlow.review])
          if (groups[flow]!.isNotEmpty)
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: ExpansionTile(
                key: PageStorageKey((period.start, flow)),
                title: Text('${_flowLabel(flow)} (${groups[flow]!.length})'),
                subtitle: flow == CycleCashFlow.review
                    ? const Text('Belum masuk total arus kas.')
                    : null,
                childrenPadding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  for (final row in groups[flow]!)
                    Row(
                      children: [
                        Expanded(child: TransactionItem(trx: row)),
                        if (flow == CycleCashFlow.review ||
                            settings.cashFlowOverrides.containsKey(row.id))
                          _flowMenu(row),
                      ],
                    ),
                ],
              ),
            ),
      ],
    );
  }

  Future<void> _showSmallPurchases(
    List<Transaction> purchases,
    int sum,
    int threshold,
  ) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) {
      final date = DateFormat('d MMM yyyy', 'id');
      return FractionallySizedBox(
        heightFactor: .78,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Belanja kecil yang menumpuk',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                '${_money(sum)} · ${purchases.length} transaksi di bawah ${_money(threshold)}',
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.builder(
                  itemCount: purchases.length,
                  itemBuilder: (context, index) {
                    final row = purchases[index];
                    final day = DateUtils.dateOnly(row.time);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (index == 0 ||
                            day !=
                                DateUtils.dateOnly(purchases[index - 1].time))
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
                            child: Text(
                              date.format(day),
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ),
                        TransactionItem(
                          trx: row,
                          onTap: () {
                            Navigator.pop(context);
                            this.context.push(
                              '/transaction/${Uri.encodeComponent(row.id)}',
                            );
                          },
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _flowMenu(Transaction row, {bool compact = false}) =>
      PopupMenuButton<CycleCashFlow>(
        padding: compact ? EdgeInsets.zero : const EdgeInsets.all(8),
        icon: compact ? const Icon(Icons.more_horiz, size: 18) : null,
        tooltip: 'Tentukan arus kas',
        onSelected: (selected) => _update((current) {
          final overrides = {...current.cashFlowOverrides};
          if (selected == CycleCashFlow.review) {
            overrides.remove(row.id);
          } else {
            overrides[row.id] = selected;
          }
          return current.copyWith(cashFlowOverrides: overrides);
        }),
        itemBuilder: (_) => [
          for (final option in CycleCashFlow.values)
            PopupMenuItem(
              value: option,
              child: Text(
                option == CycleCashFlow.review
                    ? 'Gunakan klasifikasi otomatis'
                    : _flowLabel(option),
              ),
            ),
        ],
      );

  Widget _transactionTable(
    List<Transaction> income,
    List<Transaction> expenses,
    List<Transaction> transfers,
    PaydaySettings settings,
  ) {
    final wallets = ref.watch(walletStreamProvider).valueOrNull ?? const [];
    final walletNames = {for (final wallet in wallets) wallet.id: wallet.name};
    String source(Transaction row, CycleCashFlow flow) {
      final from = walletNames[row.fromWallet];
      final to = walletNames[row.toWallet];
      final bank = BankHelper.title(row.bank);
      return switch (flow) {
        CycleCashFlow.income => 'Ke ${to ?? bank}',
        CycleCashFlow.expense => 'Dari ${from ?? bank}',
        _ when from != null && to != null => '$from → $to',
        _ when from != null => 'Dari $from',
        _ when to != null => 'Ke $to',
        _ => bank,
      };
    }

    final theme = Theme.of(context);
    final dateFormat = DateFormat('d MMM', 'id');

    Map<DateTime, List<Transaction>> byDay(List<Transaction> rows) {
      final result = <DateTime, List<Transaction>>{};
      for (final row in rows) {
        final time = row.time;
        final day = DateTime(time.year, time.month, time.day);
        result.putIfAbsent(day, () => []).add(row);
      }
      return result;
    }

    final incomeByDay = byDay(income);
    final expenseByDay = byDay(expenses);
    final transferByDay = byDay(transfers);
    final dates = {
      ...incomeByDay.keys,
      ...expenseByDay.keys,
      ...transferByDay.keys,
    }.toList()..sort((a, b) => b.compareTo(a));

    Widget label(String text, {bool heading = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 5),
      child: Text(
        text,
        style: heading
            ? theme.textTheme.labelMedium
            : theme.textTheme.bodySmall,
      ),
    );

    Widget entries(List<Transaction>? rows, CycleCashFlow flow) => rows == null
        ? label('—')
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final row in rows)
                InkWell(
                  onTap: () => context.push(
                    '/transaction/${Uri.encodeComponent(row.id)}',
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 5,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (settings.transferPairs.containsKey(row.id) ||
                            settings.cashFlowOverrides.containsKey(row.id))
                          Row(
                            children: [
                              Expanded(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    _money(row.amount),
                                    style: theme.textTheme.labelLarge,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 32,
                                height: 34,
                                child:
                                    settings.transferPairs.containsKey(row.id)
                                    ? IconButton(
                                        padding: EdgeInsets.zero,
                                        tooltip: 'Batalkan pasangan transfer',
                                        onPressed: () => _update((current) {
                                          final pairs = {
                                            ...current.transferPairs,
                                          }..remove(row.id);
                                          return current.copyWith(
                                            transferPairs: pairs,
                                          );
                                        }),
                                        icon: const Icon(
                                          Icons.link_off_outlined,
                                          size: 18,
                                        ),
                                      )
                                    : _flowMenu(row, compact: true),
                              ),
                            ],
                          )
                        else
                          Text(
                            _money(row.amount),
                            style: theme.textTheme.labelLarge,
                          ),
                        Text(
                          CategoryHelper.title(row.category),
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          source(row, flow),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );

    final border = BorderSide(color: theme.colorScheme.outlineVariant);
    final table = Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      border: TableBorder(horizontalInside: border, verticalInside: border),
      columnWidths: const {
        0: FlexColumnWidth(2),
        1: FlexColumnWidth(4),
        2: FlexColumnWidth(4),
        3: FlexColumnWidth(4),
      },
      children: [
        TableRow(
          children: [
            label('Tanggal', heading: true),
            label('Pemasukan', heading: true),
            label('Pengeluaran', heading: true),
            label('Transfer', heading: true),
          ],
        ),
        for (final date in dates)
          TableRow(
            children: [
              label(dateFormat.format(date)),
              entries(incomeByDay[date], CycleCashFlow.income),
              entries(expenseByDay[date], CycleCashFlow.expense),
              entries(transferByDay[date], CycleCashFlow.internal),
            ],
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 360) return table;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: 360, child: table),
        );
      },
    );
  }

  String _flowLabel(CycleCashFlow flow) => switch (flow) {
    CycleCashFlow.income => 'Pemasukan nyata',
    CycleCashFlow.expense => 'Pengeluaran nyata',
    CycleCashFlow.internal => 'Perpindahan internal',
    CycleCashFlow.review => 'Perlu ditinjau',
  };

  Widget _comparisonCell(String label, int amount, int count) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        children: [
          Text(label, textAlign: TextAlign.center, style: text.labelLarge),
          const SizedBox(height: 6),
          Text(
            _money(amount),
            textAlign: TextAlign.center,
            style: text.titleMedium,
          ),
          const SizedBox(height: 3),
          Text(
            '$count transaksi',
            textAlign: TextAlign.center,
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _amountRow(String label, int amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(_money(amount), style: Theme.of(context).textTheme.titleSmall),
      ],
    ),
  );

  Future<void> _update(PaydaySettings Function(PaydaySettings) change) =>
      _updatePaydaySettings(context, ref, change);
}

class PaydayPeriodSelector extends ConsumerWidget {
  const PaydayPeriodSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(paydaySettingsProvider).valueOrNull;
    final month = ref.watch(_selectedPaydayMonth);
    if (settings == null) return const SizedBox.shrink();
    final today = DateTime.now();
    final period = _selectedPeriod(settings, month, today);
    final showNext = period.month.isBefore(settings.currentPeriod(today).month);
    final theme = Theme.of(context);
    String _date(DateTime date) => DateFormat('d MMM yyyy', 'id').format(date);
    void _move(PaydayPeriod period, int offset) {
      ref.read(_selectedPaydayMonth.notifier).state = DateTime(
        period.month.year,
        period.month.month + offset,
      );
    }

    return Row(
      children: [
        IconButton(
          tooltip: 'Siklus sebelumnya',
          onPressed: () => _move(period, -1),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(
            '${_date(period.start)} – ${_date(DateTime(period.end.year, period.end.month, period.end.day - 1))}',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall,
          ),
        ),
        IconButton(
          tooltip: 'Siklus berikutnya',
          onPressed: showNext ? () => _move(period, 1) : null,
          icon: const Icon(Icons.chevron_right),
        ),
        PopupMenuButton<String>(
          tooltip: 'Pengaturan siklus gajian',
          onSelected: (action) {
            if (action == 'settings') {
              _editPaydaySettings(context, ref, settings);
            } else {
              _editStart(
                context,
                ref,
                settings,
                action == 'next'
                    ? DateTime(period.month.year, period.month.month + 1)
                    : period.month,
              );
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: 'settings',
              child: Text('Tanggal gajian dan batas'),
            ),
            PopupMenuItem(
              value: 'start',
              child: Text('Sesuaikan awal siklus ini'),
            ),
            PopupMenuItem(
              value: 'next',
              child: Text('Sesuaikan awal siklus berikutnya'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _editStart(
    BuildContext context,
    WidgetRef ref,
    PaydaySettings settings,
    DateTime month,
  ) async {
    final previous = settings
        .periodForMonth(DateTime(month.year, month.month - 1))
        .start;
    final period = settings.periodForMonth(month);
    final date = await showDatePicker(
      context: context,
      initialDate: period.start,
      firstDate: DateTime(previous.year, previous.month, previous.day + 1),
      lastDate: DateTime(period.end.year, period.end.month, period.end.day - 1),
      helpText: 'Awal siklus gajian',
    );
    if (!context.mounted || date == null) return;
    await _updatePaydaySettings(
      context,
      ref,
      (current) => current.copyWith(
        startOverrides: {
          ...current.startOverrides,
          PaydaySettings.monthKey(month): date,
        },
      ),
    );
  }
}

Future<void> _editPaydaySettings(
  BuildContext context,
  WidgetRef ref,
  PaydaySettings settings,
) async {
  final result = await showDialog<({int payday, int limit})>(
    context: context,
    builder: (_) => _PaydaySettingsDialog(settings: settings),
  );
  if (!context.mounted || result == null) return;
  await _updatePaydaySettings(
    context,
    ref,
    (current) => current.copyWith(
      payday: result.payday,
      limit: result.limit,
      startOverrides: current.payday == result.payday ? null : const {},
    ),
  );
  if (context.mounted && settings.payday != result.payday) {
    ref.read(_selectedPaydayMonth.notifier).state = null;
  }
}

Future<void> _updatePaydaySettings(
  BuildContext context,
  WidgetRef ref,
  PaydaySettings Function(PaydaySettings) change,
) async {
  try {
    await ref.read(paydaySettingsProvider.notifier).save(change);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pengaturan siklus belum bisa disimpan.')),
      );
    }
  }
}

class _PaydaySettingsDialog extends StatefulWidget {
  const _PaydaySettingsDialog({required this.settings});
  final PaydaySettings settings;

  @override
  State<_PaydaySettingsDialog> createState() => _PaydaySettingsDialogState();
}

class _PaydaySettingsDialogState extends State<_PaydaySettingsDialog> {
  final _form = GlobalKey<FormState>();
  late final _day = TextEditingController(
    text: widget.settings.payday.toString(),
  );
  late final _limit = TextEditingController(
    text: widget.settings.limit > 0 ? widget.settings.limit.toString() : '',
  );

  @override
  void dispose() {
    _day.dispose();
    _limit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Pengaturan siklus gajian'),
    content: Form(
      key: _form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _day,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Tanggal gajian (1–31)',
              ),
              validator: (text) {
                final day = int.tryParse(text ?? '');
                return day == null || day < 1 || day > 31
                    ? 'Masukkan tanggal 1–31.'
                    : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _limit,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Batas pengeluaran',
                prefixText: 'Rp ',
                helperText: 'Kosongkan untuk mematikan batas.',
              ),
              validator: (text) =>
                  text != null && text.isNotEmpty && int.tryParse(text) == null
                  ? 'Nominal terlalu besar.'
                  : null,
            ),
            if (widget.settings.startOverrides.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Mengubah tanggal gajian tetap akan menghapus penyesuaian tanggal per siklus.',
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          Navigator.pop(context, (
            payday: int.parse(_day.text),
            limit: int.tryParse(_limit.text) ?? 0,
          ));
        },
        child: const Text('Simpan'),
      ),
    ],
  );
}
