import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/transaction/domain/usecases/transfer/transfer_pairing_usecase.dart';

typedef CycleTransferCandidate = ({Transaction debit, Transaction credit});

String cycleTransferKey(CycleTransferCandidate pair) =>
    '${pair.debit.id}|${pair.credit.id}';

List<CycleTransferCandidate> findCycleTransferCandidates(
  Iterable<Transaction> rows,
  PaydaySettings settings, {
  bool includeInternalTransferLegs = false,
}) {
  final paired = {
    ...settings.transferPairs.keys,
    ...settings.transferPairs.values,
  };
  final credits = <int, List<Transaction>>{};
  final debits = <Transaction>[];

  for (final row in rows) {
    if (row.amount <= 0 || paired.contains(row.id)) continue;
    final override = settings.cashFlowOverrides[row.id];
    if (override != null && override != CycleCashFlow.internal) continue;
    final from = row.fromWallet;
    final to = row.toWallet;
    if ((row.type == TransactionType.expense ||
            (includeInternalTransferLegs &&
                row.type == TransactionType.transfer &&
                settings.flowFor(row) == CycleCashFlow.internal)) &&
        from != null &&
        from.isNotEmpty &&
        to == null) {
      debits.add(row);
    } else if (row.type == TransactionType.income &&
        to != null &&
        to.isNotEmpty &&
        from == null) {
      credits.putIfAbsent(row.amount, () => []).add(row);
    }
  }

  final candidates = <CycleTransferCandidate>[];
  final occurrences = <String, int>{};
  for (final debit in debits) {
    for (final credit in credits[debit.amount] ?? const <Transaction>[]) {
      if (debit.fromWallet == credit.toWallet ||
          credit.time.difference(debit.time).abs() >
              TransferPairingUseCase.pairingWindow) {
        continue;
      }
      final pair = (debit: debit, credit: credit);
      if (settings.dismissedTransferCandidates.contains(cycleTransferKey(pair)))
        continue;
      if (settings.flowFor(debit) == CycleCashFlow.internal &&
          settings.flowFor(credit) == CycleCashFlow.internal)
        continue;
      candidates.add(pair);
      for (final id in [debit.id, credit.id]) {
        occurrences.update(id, (count) => count + 1, ifAbsent: () => 1);
      }
    }
  }

  return candidates
      .where(
        (pair) =>
            occurrences[pair.debit.id] == 1 && occurrences[pair.credit.id] == 1,
      )
      .toList()
    ..sort((a, b) => b.debit.time.compareTo(a.debit.time));
}

List<Transaction> combineCycleTransfers(
  List<Transaction> internal,
  PaydaySettings settings,
) {
  final byId = {for (final row in internal) row.id: row};
  final matchedCredits = <String>{};
  final combined = <String, Transaction>{};
  for (final entry in settings.transferPairs.entries) {
    final debit = byId[entry.key];
    final credit = byId[entry.value];
    if (debit == null || credit == null) continue;
    matchedCredits.add(credit.id);
    combined[debit.id] = debit.copyWith(
      type: TransactionType.transfer,
      toWallet: credit.toWallet,
    );
  }
  return [
    for (final row in internal)
      if (!matchedCredits.contains(row.id)) combined[row.id] ?? row,
  ];
}

/// Projects confirmed transfer evidence into the cycle without editing the ledger.
({List<Transaction> rows, PaydaySettings settings}) projectCycleTransfers(
  List<Transaction> rows,
  PaydaySettings settings, {
  PaydayPeriod? period,
}) {
  settings = settings.withValidTransferPairs(rows);
  final represented = <String>{};
  final paired = {
    ...settings.transferPairs.keys,
    ...settings.transferPairs.values,
  };
  final window = TransferPairingUseCase.pairingWindow;
  final contextRows = period == null
      ? rows
      : rows
            .where(
              (row) =>
                  !row.time.isBefore(period.start.subtract(window)) &&
                  !row.time.isAfter(period.end.add(window)),
            )
            .toList();
  final confirmed = <int, List<Transaction>>{};
  for (final row in rows) {
    if (row.type == TransactionType.transfer &&
        row.fromWallet != null &&
        row.toWallet != null) {
      confirmed.putIfAbsent(row.amount, () => []).add(row);
    }
  }
  String normalize(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  for (final row in contextRows) {
    if (paired.contains(row.id) ||
        settings.cashFlowOverrides.containsKey(row.id))
      continue;
    final text = normalize(row.rawText);
    if (text.isEmpty) continue;
    final count = (confirmed[row.amount] ?? const <Transaction>[])
        .where(
          (transfer) =>
              transfer.time.difference(row.time).abs() <= window &&
              ((row.type == TransactionType.expense &&
                      row.fromWallet == transfer.fromWallet &&
                      row.toWallet == null) ||
                  (row.type == TransactionType.income &&
                      row.toWallet == transfer.toWallet &&
                      row.fromWallet == null)) &&
              (normalize(transfer.rawText) == text ||
                  transfer.rawText
                      .split(RegExp(r'\n+|(?<=\.)\s+'))
                      .any((line) => normalize(line) == text)),
        )
        .length;
    if (count == 1) represented.add(row.id);
  }

  final remaining = contextRows
      .where((row) => !represented.contains(row.id))
      .toList();
  final inferred = {
    for (final pair in findCycleTransferCandidates(
      remaining,
      settings,
      includeInternalTransferLegs: true,
    ))
      if (settings.flowFor(pair.debit) == CycleCashFlow.internal ||
          settings.flowFor(pair.credit) == CycleCashFlow.internal)
        pair.debit.id: pair.credit.id,
  };
  return (
    rows: period == null
        ? remaining
        : settings.transactionsIn(period, remaining),
    settings: settings.copyWith(
      transferPairs: {...settings.transferPairs, ...inferred},
    ),
  );
}
