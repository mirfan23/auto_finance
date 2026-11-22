import 'package:auto_finance/features/analytics/domain/cycle_transfer_candidate.dart';
import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final time = DateTime(2026, 11, 17, 7, 51);
  final debit = Transaction(
    id: 'debit',
    bank: 'Jago',
    fromWallet: 'jago',
    amount: 350000,
    type: TransactionType.expense,
    category: TransactionCategory.other,
    rawText: 'Uang keluar',
    time: time,
  );
  final credit = debit.copyWith(
    id: 'credit',
    fromWallet: null,
    toWallet: 'wallet-b',
    type: TransactionType.income,
    time: time.add(const Duration(seconds: 60)),
  );

  test(
    'nominates same amount across different owned wallets at 60 seconds',
    () {
      const settings = PaydaySettings();
      expect(findCycleTransferCandidates([debit, credit], settings).single, (
        debit: debit,
        credit: credit,
      ));
      expect(
        findCycleTransferCandidates([
          debit,
          credit.copyWith(time: time.add(const Duration(seconds: 61))),
        ], settings),
        isEmpty,
      );
      expect(
        findCycleTransferCandidates([
          debit,
          credit.copyWith(toWallet: 'jago'),
        ], settings),
        isEmpty,
      );
    },
  );

  test('skips ambiguous pairs and honors a manual external classification', () {
    expect(
      findCycleTransferCandidates([
        debit,
        credit,
        credit.copyWith(id: 'other'),
      ], const PaydaySettings()),
      isEmpty,
    );
    expect(
      findCycleTransferCandidates(
        [debit, credit],
        const PaydaySettings(
          cashFlowOverrides: {'debit': CycleCashFlow.expense},
        ),
      ),
      isEmpty,
    );
  });

  test(
    'confirmation excludes both legs from cash flow and merges the display',
    () {
      const settings = PaydaySettings(transferPairs: {'debit': 'credit'});
      final rows = [debit, credit];
      expect(settings.totalOf(rows, CycleCashFlow.income), 0);
      expect(settings.totalOf(rows, CycleCashFlow.expense), 0);
      final combined = combineCycleTransfers(rows, settings).single;
      expect(combined.amount, 350000);
      expect(combined.fromWallet, 'jago');
      expect(combined.toWallet, 'wallet-b');
      expect(
        settings.withValidTransferPairs([debit]).flowFor(debit),
        CycleCashFlow.expense,
      );
    },
  );
  test(
    'cycle links a unique counterpart from a previously reviewed internal leg',
    () {
      const settings = PaydaySettings(
        cashFlowOverrides: {'debit': CycleCashFlow.internal},
      );
      final projection = projectCycleTransfers([debit, credit], settings);
      expect(projection.settings.flowFor(credit), CycleCashFlow.internal);
      expect(
        combineCycleTransfers(
          projection.rows,
          projection.settings,
        ).single.toWallet,
        'wallet-b',
      );
      expect(settings.transferPairs, isEmpty);
      final ambiguous = projectCycleTransfers([
        debit,
        credit,
        credit.copyWith(id: 'other'),
      ], settings);
      expect(ambiguous.settings.flowFor(credit), CycleCashFlow.income);
    },
  );

  test(
    'cycle excludes a separate copy only if a saved transfer contains the source text',
    () {
      final transfer = debit.copyWith(
        id: 'transfer_saved',
        type: TransactionType.transfer,
        toWallet: credit.toWallet,
        rawText: 'Pesan perpindahan. ${credit.rawText}',
      );
      final unrelated = credit.copyWith(
        id: 'unrelated',
        rawText: 'Pembayaran berbeda',
      );
      final projection = projectCycleTransfers([
        transfer,
        credit,
        unrelated,
      ], const PaydaySettings());
      expect(projection.rows.map((row) => row.id), [
        'transfer_saved',
        'unrelated',
      ]);
    },
  );
  test('saved transfers mask legacy copies even across the cycle boundary', () {
    const settings = PaydaySettings();
    final boundary = DateTime(2026, 11, 25);
    final oldCredit = credit.copyWith(
      time: boundary.subtract(const Duration(seconds: 20)),
    );
    final transfer = debit.copyWith(
      id: 'transfer_saved',
      type: TransactionType.transfer,
      toWallet: oldCredit.toWallet,
      rawText: 'Pesan debit\nUang keluar',
      time: boundary,
    );
    final unrelated = oldCredit.copyWith(id: 'unrelated', rawText: 'keluar');
    final result = projectCycleTransfers(
      [oldCredit, unrelated, transfer],
      settings,
      period: settings.currentPeriod(oldCredit.time),
    );
    expect(result.rows.map((row) => row.id), ['unrelated']);
    expect(
      result.settings.totalOf(result.rows, CycleCashFlow.income),
      unrelated.amount,
    );
  });
}
